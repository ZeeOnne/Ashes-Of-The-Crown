import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../game_engine/game_engine.dart';
import 'inbound_gate.dart';
import 'message_framer.dart';
import 'peer_link.dart';
import 'protocol.dart';
import 'serialization.dart';

/// Player-hosted TCP server that owns the authoritative lobby and game.
///
/// The host player participates through the same [HostedGameSession] rules as
/// remote clients, but without a socket. Every remote connection receives a
/// server-generated player id after `hello`; all later requests are authorized
/// against that connection-bound id, never against client-supplied identity.
///
/// The same server powers both transports:
/// * LAN play accepts plain TCP sockets directly (no [inboundGate]).
/// * Private online play installs an [inboundGate] that authenticates and
///   decrypts each inbound connection (direct or relay) before it reaches this
///   protocol layer. Lobby and game authority are identical in both cases.
class LanHostServer implements MultiplayerHostSession {
  LanHostServer({
    required LobbyCreationConfig config,
    this.requestedPort = defaultLanPort,
    this.inboundGate,
    this.helloTimeout = const Duration(seconds: 10),
    this.maxConnections = 32,
  }) : localPlayerId = config.hostId,
       _session = HostedGameSession(Lobby.create(config));

  @override
  final String localPlayerId;

  /// Port requested when [start] binds the listening socket (0 = ephemeral).
  final int requestedPort;

  /// Optional authentication gate for private online inbound connections.
  final InboundConnectionGate? inboundGate;

  /// Time an unauthenticated connection may stay open before `hello`.
  final Duration helloTimeout;

  /// Hard cap on simultaneous peer connections (8 players plus handshakes).
  final int maxConnections;

  final HostedGameSession _session;
  final StreamController<MultiplayerEvent> _events =
      StreamController<MultiplayerEvent>.broadcast(sync: true);
  final Set<_HostPeer> _peers = <_HostPeer>{};

  ServerSocket? _server;
  StreamSubscription<Socket>? _acceptSubscription;
  int? _boundPort;
  List<String> _addresses = const <String>[];
  bool _running = false;
  bool _closing = false;
  bool _disposed = false;
  int _nextGuestNumber = 0;

  @override
  LobbyState get lobbyState {
    return _session.lobbyState;
  }

  @override
  GameState? get gameState => _session.gameState;

  @override
  bool get isRunning => _running;

  @override
  int? get port => _boundPort;

  @override
  List<String> get addresses => _addresses;

  @override
  Stream<MultiplayerEvent> get events => _events.stream;

  String get _lobbyId => _session.lobbyState.lobbyId;

  ProtocolMessage _outgoing(
    ProtocolMessageType type, {
    Map<String, Object?> payload = const <String, Object?>{},
    String? replyTo,
  }) => ProtocolMessage.create(
    type: type,
    replyTo: replyTo,
    sessionId: _lobbyId,
    senderId: localPlayerId,
    payload: payload,
  );

  @override
  Future<MultiplayerOperationResult> start() async {
    if (_disposed || _closing) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'The LAN server has already been stopped.',
      );
    }
    if (_running) {
      return const MultiplayerOperationResult.accepted(
        'The LAN server is already running.',
      );
    }
    if (requestedPort < 0 || requestedPort > 65535) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Port must be between 0 and 65535.',
      );
    }
    try {
      final server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        requestedPort,
      );
      if (_disposed || _closing) {
        await server.close();
        return MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.internalError,
          'The LAN server was stopped while starting.',
        );
      }
      _server = server;
      _boundPort = server.port;
      _running = true;
      _addresses = await _discoverAddresses();
      if (_disposed || _closing) {
        await server.close();
        _server = null;
        _running = false;
        return MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.internalError,
          'The LAN server was stopped while starting.',
        );
      }
      _acceptSubscription = server.listen(
        _handleConnection,
        onError: (Object error) {
          _events.add(
            MultiplayerErrorEvent(
              NetworkError(
                NetworkErrorCode.internalError,
                'The LAN server socket reported an error: $error',
              ),
            ),
          );
        },
      );
      return MultiplayerOperationResult.accepted(
        'LAN server listening on port ${server.port}.',
      );
    } on SocketException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Could not open TCP port $requestedPort for the LAN server: '
        '${error.message}. Check that the port is free and allowed by the '
        'firewall.',
      );
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Could not start the LAN server: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(
    String actorId,
    FactionId factionId,
  ) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    try {
      _session.assignFaction(actorId, factionId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted('Faction selected.');
  }

  @override
  Future<MultiplayerOperationResult> setReady(
    String actorId,
    bool ready,
  ) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    try {
      _session.setReady(actorId, ready);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted();
  }

  @override
  Future<MultiplayerOperationResult> updateSettings(
    String actorId,
    LobbySettings settings,
  ) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    try {
      _session.updateSettings(actorId, settings);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted('Lobby settings updated.');
  }

  @override
  Future<MultiplayerOperationResult> removePlayer(
    String actorId,
    String playerId,
  ) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    try {
      _session.removePlayer(actorId, playerId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    final removedPeer = _peerForPlayer(playerId);
    if (removedPeer != null) {
      _sendMessage(
        removedPeer,
        _outgoing(
          ProtocolMessageType.sessionEnded,
          payload: <String, Object?>{
            'message': 'The host removed you from the lobby.',
            'byHost': true,
          },
        ),
      );
    }
    _emitLobbyUpdated();
    if (removedPeer != null) {
      _closePeer(removedPeer, flush: true);
    }
    return const MultiplayerOperationResult.accepted('Player removed.');
  }

  @override
  Future<MultiplayerGameStartResult> startGame(String actorId) async {
    if (actorId != localPlayerId) {
      return const MultiplayerGameStartResult.rejected(
        NetworkError(
          NetworkErrorCode.unauthorized,
          'Only the host can start the game.',
        ),
      );
    }
    final GameState game;
    try {
      game = _session.startGame(actorId);
    } on LobbyException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(_mapLobbyError(error.error), error.message),
      );
    } on GameSetupException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(_mapSetupError(error.error), error.message),
      );
    } on HostedSessionException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(error.code, error.message),
      );
    }
    final lobby = _session.lobbyState;
    _events.add(GameStartedEvent(lobbyState: lobby, gameState: game));
    _broadcastProtocol(
      _outgoing(
        ProtocolMessageType.gameStarted,
        payload: <String, Object?>{
          'lobbyState': LobbyCodec.toJson(lobby),
          'gameState': GameStateCodec.toJson(game),
        },
      ),
    );
    return MultiplayerGameStartResult.accepted(game);
  }

  @override
  Future<MultiplayerOperationResult> closeLobby(String actorId) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'The LAN server has already been stopped.',
      );
    }
    try {
      _session.closeLobby(actorId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _events.add(LobbyUpdatedEvent(_session.lobbyState));
    await _shutdown(
      notifyClients: true,
      message: 'The host closed the lobby.',
      byHost: true,
    );
    _events.add(
      const SessionEndedEvent(
        message: 'The host closed the lobby.',
        byHost: true,
        connectionLost: false,
      ),
    );
    return const MultiplayerOperationResult.accepted('Lobby closed.');
  }

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    String actorId,
    GameCommandRequest request,
  ) async {
    if (actorId != localPlayerId) return _unauthorizedHostAction();
    final attempt = _applyGameCommand(actorId, request);
    if (attempt.outcome != null) {
      _emitGameUpdated(attempt.outcome!.state);
    }
    return attempt.result;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _shutdown(
      notifyClients: true,
      message: 'The host closed the session.',
      byHost: true,
    );
    await _events.close();
  }

  // ---------------------------------------------------------------------
  // Connection management

  /// Accepts a socket that did not arrive through the listening server, e.g.
  /// the host side of a relay pairing. Applies exactly the same authentication
  /// gate and protocol limits as a direct inbound socket.
  Future<bool> acceptExternalConnection(Socket socket) async {
    if (!_running || _closing || _disposed || _peers.length >= maxConnections) {
      socket.destroy();
      return false;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional socket option; ignore unsupported platforms.
    }
    final gate = inboundGate;
    if (gate == null) {
      _attachPeer(_HostPeer(SocketByteLink(socket)));
      return true;
    }
    await _acceptGated(socket, gate);
    return true;
  }

  void _handleConnection(Socket socket) {
    if (!_running || _closing || _disposed || _peers.length >= maxConnections) {
      socket.destroy();
      return;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Platform may not support the option; continue with defaults.
    }
    final gate = inboundGate;
    if (gate == null) {
      _attachPeer(_HostPeer(SocketByteLink(socket)));
      return;
    }
    unawaited(_acceptGated(socket, gate));
  }

  Future<void> _acceptGated(Socket socket, InboundConnectionGate gate) async {
    InboundAuthorization? authorization;
    try {
      authorization = await gate.authorize(socket);
    } catch (_) {
      authorization = null;
    }
    if (authorization == null ||
        !_running ||
        _closing ||
        _disposed ||
        _peers.length >= maxConnections) {
      try {
        authorization?.link.destroy();
      } catch (_) {
        // Ignore cleanup failures for rejected connections.
      }
      try {
        socket.destroy();
      } catch (_) {
        // Ignore cleanup failures for rejected connections.
      }
      return;
    }
    _attachPeer(
      _HostPeer(
        authorization.link,
        authorizedDisplayName: authorization.displayName,
      ),
    );
  }

  /// Accepts an already-paired relay stream through the same authorization
  /// gate used for direct sockets. Used by the private online host when a
  /// joiner attaches through a relay pairing.
  Future<void> acceptPeerLink(ByteLink link, InboundConnectionGate gate) async {
    InboundAuthorization? authorization;
    try {
      authorization = await gate.authorizeLink(link);
    } catch (_) {
      authorization = null;
    }
    if (authorization == null ||
        !_running ||
        _closing ||
        _disposed ||
        _peers.length >= maxConnections) {
      try {
        authorization?.link.destroy();
      } catch (_) {}
      try {
        link.destroy();
      } catch (_) {}
      return;
    }
    _attachPeer(
      _HostPeer(
        authorization.link,
        authorizedDisplayName: authorization.displayName,
      ),
    );
  }

  void _attachPeer(_HostPeer peer) {
    _peers.add(peer);
    peer.helloTimeoutTimer = Timer(helloTimeout, () {
      if (!peer.authenticated && !peer.closed && !peer.cleaned) {
        _closePeer(peer);
      }
    });
    try {
      peer.subscription = peer.link.incoming.listen(
        (data) => _onPeerData(peer, data),
        onError: (Object _, StackTrace _) {
          _handlePeerClosed(peer);
        },
        onDone: () {
          _handlePeerClosed(peer);
        },
        cancelOnError: true,
      );
    } catch (_) {
      _handlePeerClosed(peer);
    }
  }

  void _onPeerData(_HostPeer peer, List<int> data) {
    if (peer.closed || peer.cleaned) return;
    final List<Uint8List> frames;
    try {
      frames = peer.framer.addChunk(data);
    } on FrameFormatException catch (error) {
      _sendProtocolError(peer, NetworkErrorCode.invalidMessage, error.message);
      _closePeer(peer, flush: true);
      return;
    }
    for (final frame in frames) {
      if (peer.closed || peer.cleaned) break;
      _handleFrame(peer, frame);
    }
  }

  void _handleFrame(_HostPeer peer, Uint8List frame) {
    final ProtocolMessage message;
    try {
      message = ProtocolCodec.decode(frame);
    } on ProtocolException catch (error) {
      _sendProtocolError(peer, error.code, error.message);
      _closePeer(peer, flush: true);
      return;
    }
    _handleMessage(peer, message);
  }

  void _handleMessage(_HostPeer peer, ProtocolMessage message) {
    if (message.type == ProtocolMessageType.hello) {
      _handleHello(peer, message);
      return;
    }
    if (!peer.authenticated || peer.playerId == null) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.notAuthenticated,
        'Send a hello message before any other request.',
        replyTo: message.messageId,
      );
      return;
    }
    final identity = peer.playerId!;
    if (message.senderId != null && message.senderId != identity) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidIdentity,
        'Sender identity does not match this connection.',
        replyTo: message.messageId,
      );
      return;
    }
    if (message.sessionId != null && message.sessionId != _lobbyId) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidIdentity,
        'Session identity does not match this lobby.',
        replyTo: message.messageId,
      );
      return;
    }
    final payload = message.payload;
    if (payload.containsKey('playerId')) {
      final claimed = payload['playerId'];
      if (claimed is! String || claimed != identity) {
        _sendProtocolError(
          peer,
          NetworkErrorCode.invalidIdentity,
          'Players cannot act as another player.',
          replyTo: message.messageId,
        );
        return;
      }
    }
    switch (message.type) {
      case ProtocolMessageType.assignFaction:
        _handleAssignFaction(peer, message);
      case ProtocolMessageType.setReady:
        _handleSetReady(peer, message);
      case ProtocolMessageType.leaveLobby:
        _sendCommandResult(
          peer,
          message,
          accepted: true,
          message: 'Left the lobby.',
        );
        _closePeer(peer, flush: true);
      case ProtocolMessageType.gameCommand:
        _handleGameCommand(peer, message);
      case ProtocolMessageType.ping:
        _sendMessage(
          peer,
          _outgoing(
            ProtocolMessageType.pong,
            replyTo: message.messageId,
            payload: const <String, Object?>{},
          ),
        );
      case ProtocolMessageType.pong:
        return;
      case ProtocolMessageType.updateSettings:
      case ProtocolMessageType.removePlayer:
      case ProtocolMessageType.startGame:
      case ProtocolMessageType.closeLobby:
        _sendProtocolError(
          peer,
          NetworkErrorCode.unauthorized,
          'Only the host can perform "${message.type.name}".',
          replyTo: message.messageId,
        );
      case ProtocolMessageType.lobbyState:
      case ProtocolMessageType.gameStarted:
      case ProtocolMessageType.gameState:
      case ProtocolMessageType.welcome:
      case ProtocolMessageType.commandResult:
      case ProtocolMessageType.error:
      case ProtocolMessageType.sessionEnded:
        _sendProtocolError(
          peer,
          NetworkErrorCode.unauthorized,
          'Clients cannot send "${message.type.name}" messages or replace '
          'authoritative state.',
          replyTo: message.messageId,
        );
      case ProtocolMessageType.hello:
        return;
    }
  }

  void _handleHello(_HostPeer peer, ProtocolMessage message) {
    if (peer.authenticated) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidMessage,
        'This connection has already joined the lobby.',
        replyTo: message.messageId,
      );
      return;
    }
    if (message.payload.containsKey('playerId') || message.senderId != null) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidIdentity,
        'Player identity is assigned by the host.',
        replyTo: message.messageId,
      );
      return;
    }
    if (message.sessionId != null && message.sessionId != _lobbyId) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidIdentity,
        'Session identity does not match this lobby.',
        replyTo: message.messageId,
      );
      return;
    }
    final rawName = message.payload['displayName'];
    if (rawName is! String ||
        rawName.trim().isEmpty ||
        rawName.trim().length > 40) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidPlayerProfile,
        'Display name must be between 1 and 40 characters.',
        replyTo: message.messageId,
      );
      return;
    }
    final displayName = rawName.trim();
    if (peer.authorizedDisplayName != null &&
        peer.authorizedDisplayName != displayName) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidIdentity,
        'The display name does not match the approved join request.',
        replyTo: message.messageId,
      );
      _closePeer(peer, flush: true);
      return;
    }
    final playerId = _generateGuestId();
    try {
      _session.addPlayer(playerId, displayName);
    } on LobbyException catch (error) {
      final code = _mapLobbyError(error.error);
      _sendProtocolError(peer, code, error.message, replyTo: message.messageId);
      if (error.error == LobbyError.lobbyFull ||
          error.error == LobbyError.lobbyStartedOrClosed) {
        _closePeer(peer, flush: true);
      }
      return;
    }
    peer.playerId = playerId;
    peer.authenticated = true;
    final lobby = _session.lobbyState;
    _sendMessage(
      peer,
      _outgoing(
        ProtocolMessageType.welcome,
        replyTo: message.messageId,
        payload: <String, Object?>{
          'playerId': playerId,
          'lobbyState': LobbyCodec.toJson(lobby),
        },
      ),
    );
    _emitLobbyUpdated();
  }

  void _handleAssignFaction(_HostPeer peer, ProtocolMessage message) {
    final rawFaction = message.payload['factionId'];
    final faction = rawFaction is String
        ? _enumByName(FactionId.values, rawFaction)
        : null;
    if (faction == null) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidMessage,
        'assignFaction requires a valid "factionId".',
        replyTo: message.messageId,
      );
      return;
    }
    try {
      _session.assignFaction(peer.playerId!, faction);
    } on LobbyException catch (error) {
      _sendCommandResult(
        peer,
        message,
        accepted: false,
        error: NetworkError(_mapLobbyError(error.error), error.message),
      );
      return;
    }
    _emitLobbyUpdated();
    _sendCommandResult(
      peer,
      message,
      accepted: true,
      message: 'Faction selected.',
    );
  }

  void _handleSetReady(_HostPeer peer, ProtocolMessage message) {
    final rawReady = message.payload['ready'];
    if (rawReady is! bool) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidMessage,
        'setReady requires a boolean "ready" value.',
        replyTo: message.messageId,
      );
      return;
    }
    try {
      _session.setReady(peer.playerId!, rawReady);
    } on LobbyException catch (error) {
      _sendCommandResult(
        peer,
        message,
        accepted: false,
        error: NetworkError(_mapLobbyError(error.error), error.message),
      );
      return;
    }
    _emitLobbyUpdated();
    _sendCommandResult(peer, message, accepted: true);
  }

  void _handleGameCommand(_HostPeer peer, ProtocolMessage message) {
    GameCommandRequest request;
    try {
      request = GameCommandRequest.fromJson(message.payload);
    } on ArgumentError catch (error) {
      _sendProtocolError(
        peer,
        NetworkErrorCode.invalidMessage,
        error.toString(),
        replyTo: message.messageId,
      );
      return;
    }
    final attempt = _applyGameCommand(peer.playerId!, request);
    if (attempt.outcome != null) {
      _emitGameUpdated(attempt.outcome!.state);
      _sendCommandResult(
        peer,
        message,
        accepted: true,
        message: attempt.result.message,
      );
    } else {
      _sendCommandResult(
        peer,
        message,
        accepted: false,
        error: attempt.result.error,
      );
    }
  }

  _CommandAttempt _applyGameCommand(
    String playerId,
    GameCommandRequest request,
  ) {
    try {
      final outcome = _session.submitGameCommand(playerId, request);
      return _CommandAttempt(
        result: MultiplayerOperationResult.accepted(outcome.message),
        outcome: outcome,
      );
    } on GameCommandException catch (error) {
      return _CommandAttempt.failure(NetworkErrorCode.outOfTurn, error.message);
    } on ConstructionException catch (error) {
      return _CommandAttempt.failure(
        NetworkErrorCode.invalidAction,
        error.message,
      );
    } on MilitaryCommandException catch (error) {
      return _CommandAttempt.failure(
        NetworkErrorCode.invalidAction,
        error.message,
      );
    } on PoliticalException catch (error) {
      return _CommandAttempt.failure(
        _mapPoliticalError(error.error),
        error.message,
      );
    } on HostedSessionException catch (error) {
      return _CommandAttempt.failure(error.code, error.message);
    } on LobbyException catch (error) {
      return _CommandAttempt.failure(
        _mapLobbyError(error.error),
        error.message,
      );
    } catch (error) {
      return _CommandAttempt.failure(
        NetworkErrorCode.internalError,
        'The host could not process the command: $error',
      );
    }
  }

  NetworkErrorCode _mapPoliticalError(PoliticalError error) {
    switch (error) {
      case PoliticalError.notActivePlayer:
        return NetworkErrorCode.outOfTurn;
      case PoliticalError.unknownPlayer:
      case PoliticalError.claimNotYours:
      case PoliticalError.notProposer:
      case PoliticalError.notReceiver:
      case PoliticalError.coronationNotClaimant:
        return NetworkErrorCode.unauthorized;
      default:
        return NetworkErrorCode.invalidAction;
    }
  }

  void _handlePeerClosed(_HostPeer peer) {
    if (peer.closed) return;
    peer.closed = true;
    _peers.remove(peer);
    peer.helloTimeoutTimer?.cancel();
    peer.link.destroy();
    _cleanupPeer(peer);
  }

  void _closePeer(_HostPeer peer, {bool flush = false}) {
    if (peer.closed) return;
    peer.closed = true;
    _peers.remove(peer);
    peer.helloTimeoutTimer?.cancel();
    if (flush) {
      unawaited(_flushAndClose(peer.link));
    } else {
      peer.link.destroy();
    }
    _cleanupPeer(peer);
  }

  void _cleanupPeer(_HostPeer peer) {
    if (peer.cleaned) {
      return;
    }
    peer.cleaned = true;
    peer.helloTimeoutTimer?.cancel();
    if (_disposed) {
      return;
    }
    final playerId = peer.playerId;
    if (!peer.authenticated || playerId == null) {
      return;
    }
    try {
      if (_session.removeDisconnectedPlayer(playerId)) {
        _emitLobbyUpdated();
      } else {}
    } catch (_) {}
  }

  Future<void> _shutdown({
    required bool notifyClients,
    required String message,
    required bool byHost,
  }) async {
    if (_closing) return;
    _closing = true;
    _running = false;
    final peers = _peers.toList();
    if (notifyClients) {
      final ended = _outgoing(
        ProtocolMessageType.sessionEnded,
        payload: <String, Object?>{'message': message, 'byHost': byHost},
      );
      for (final peer in peers) {
        if (peer.authenticated && !peer.closed && !peer.cleaned) {
          _sendMessage(peer, ended);
        }
      }
    }
    for (final peer in peers) {
      peer.closed = true;
      peer.cleaned = true;
      peer.helloTimeoutTimer?.cancel();
    }
    _peers.clear();
    final subscription = _acceptSubscription;
    _acceptSubscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {
      // Ignore cancellation errors during shutdown.
    }
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {
        // Ignore close errors during shutdown.
      }
    }
    await Future.wait(peers.map((peer) => _flushAndClose(peer.link)));
  }

  Future<void> _flushAndClose(ByteLink link) async {
    try {
      await link.close().timeout(const Duration(seconds: 1));
    } catch (_) {
      link.destroy();
    }
  }

  // ---------------------------------------------------------------------
  // Sending helpers

  void _sendMessage(_HostPeer peer, ProtocolMessage message) {
    if (peer.closed || peer.cleaned) {
      return;
    }
    try {
      final frame = MessageFramer.encodeFrame(ProtocolCodec.encode(message));
      peer.link.add(frame);
      unawaited(peer.link.flush().catchError((Object _) {}));
    } catch (error) {
      _closePeer(peer);
    }
  }

  void _sendProtocolError(
    _HostPeer peer,
    NetworkErrorCode code,
    String message, {
    String? replyTo,
  }) {
    _sendMessage(
      peer,
      _outgoing(
        ProtocolMessageType.error,
        replyTo: replyTo,
        payload: <String, Object?>{'code': code.name, 'message': message},
      ),
    );
  }

  void _sendCommandResult(
    _HostPeer peer,
    ProtocolMessage request, {
    required bool accepted,
    String message = '',
    NetworkError? error,
  }) {
    _sendMessage(
      peer,
      _outgoing(
        ProtocolMessageType.commandResult,
        replyTo: request.messageId,
        payload: <String, Object?>{
          'accepted': accepted,
          'message': message.isEmpty ? (error?.message ?? '') : message,
          if (error != null)
            'error': <String, Object?>{
              'code': error.code.name,
              'message': error.message,
            },
        },
      ),
    );
  }

  void _broadcastProtocol(ProtocolMessage message) {
    final peers = _peers.toList();
    for (final peer in peers) {
      if (peer.authenticated && !peer.closed && !peer.cleaned) {
        _sendMessage(peer, message);
      } else {}
    }
  }

  void _emitLobbyUpdated() {
    final state = _session.lobbyState;
    _events.add(LobbyUpdatedEvent(state));
    _broadcastProtocol(
      _outgoing(
        ProtocolMessageType.lobbyState,
        payload: <String, Object?>{'lobbyState': LobbyCodec.toJson(state)},
      ),
    );
  }

  void _emitGameUpdated(GameState state) {
    _events.add(GameUpdatedEvent(state));
    _broadcastProtocol(
      _outgoing(
        ProtocolMessageType.gameState,
        payload: <String, Object?>{'gameState': GameStateCodec.toJson(state)},
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Mapping and discovery helpers

  String _generateGuestId() {
    while (true) {
      _nextGuestNumber++;
      final candidate = 'player-$_nextGuestNumber';
      if (candidate == localPlayerId) continue;
      if (_session.lobbyState.playerById(candidate) == null) return candidate;
    }
  }

  _HostPeer? _peerForPlayer(String playerId) {
    for (final peer in _peers) {
      if (peer.authenticated && peer.playerId == playerId) return peer;
    }
    return null;
  }

  MultiplayerOperationResult _unauthorizedHostAction() =>
      MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.unauthorized,
        'Only the host can perform that action.',
      );

  MultiplayerOperationResult _fromLobbyException(LobbyException error) =>
      MultiplayerOperationResult.rejectedMessage(
        _mapLobbyError(error.error),
        error.message,
      );

  static Future<List<String>> _discoverAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final addresses = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            addresses.add(address.address);
          }
        }
      }
      if (addresses.isEmpty) {
        addresses.add(InternetAddress.loopbackIPv4.address);
      }
      addresses.sort((a, b) {
        final score = _addressPriority(b).compareTo(_addressPriority(a));
        return score != 0 ? score : a.compareTo(b);
      });
      return List<String>.unmodifiable(addresses);
    } catch (_) {
      return const <String>['127.0.0.1'];
    }
  }

  static int _addressPriority(String address) {
    if (address.startsWith('192.168.')) return 3;
    if (address.startsWith('10.')) return 2;
    final parts = address.split('.');
    if (parts.length == 4) {
      final first = int.tryParse(parts[0]);
      final second = int.tryParse(parts[1]);
      if (first == 172 && second != null && second >= 16 && second <= 31) {
        return 2;
      }
      if (first == 169 && second == 254) return 0;
    }
    return 1;
  }

  static T? _enumByName<T extends Enum>(List<T> values, String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static String _agreementName(AgreementType type) {
    switch (type) {
      case AgreementType.alliance:
        return 'alliance';
      case AgreementType.nonAggressionPact:
        return 'non-aggression pact';
      case AgreementType.tradeAgreement:
        return 'trade agreement';
      case AgreementType.tribute:
        return 'tribute';
      case AgreementType.vassalage:
        return 'vassalage';
    }
  }

  static NetworkErrorCode _mapLobbyError(LobbyError error) {
    switch (error) {
      case LobbyError.invalidPlayerCount:
      case LobbyError.invalidSettings:
        return NetworkErrorCode.invalidSettings;
      case LobbyError.invalidPlayerProfile:
        return NetworkErrorCode.invalidPlayerProfile;
      case LobbyError.duplicatePlayerId:
        return NetworkErrorCode.invalidIdentity;
      case LobbyError.duplicateFaction:
        return NetworkErrorCode.duplicateFaction;
      case LobbyError.playerNotFound:
        return NetworkErrorCode.playerNotFound;
      case LobbyError.notHost:
        return NetworkErrorCode.unauthorized;
      case LobbyError.lobbyStartedOrClosed:
        return NetworkErrorCode.lobbyStartedOrClosed;
      case LobbyError.lobbyFull:
        return NetworkErrorCode.lobbyFull;
      case LobbyError.missingFaction:
      case LobbyError.playerNotReady:
      case LobbyError.cannotStart:
        return NetworkErrorCode.lobbyNotReady;
    }
  }

  static NetworkErrorCode _mapSetupError(GameSetupError error) {
    switch (error) {
      case GameSetupError.invalidPlayerCount:
        return NetworkErrorCode.invalidSettings;
      case GameSetupError.invalidPlayerProfile:
        return NetworkErrorCode.invalidPlayerProfile;
      case GameSetupError.duplicatePlayerId:
        return NetworkErrorCode.invalidIdentity;
      case GameSetupError.duplicateFaction:
        return NetworkErrorCode.duplicateFaction;
      case GameSetupError.unsupportedPlayerController:
        return NetworkErrorCode.invalidSettings;
    }
  }
}

class _HostPeer {
  _HostPeer(this.link, {this.authorizedDisplayName});

  final ByteLink link;
  final String? authorizedDisplayName;
  final MessageFramer framer = MessageFramer();
  Timer? helloTimeoutTimer;
  String? playerId;
  bool authenticated = false;
  bool closed = false;
  bool cleaned = false;
  StreamSubscription<Uint8List>? subscription;
}

class _CommandAttempt {
  const _CommandAttempt({required this.result, this.outcome});

  _CommandAttempt.failure(NetworkErrorCode code, String message)
    : result = MultiplayerOperationResult.rejectedMessage(code, message),
      outcome = null;

  final MultiplayerOperationResult result;
  final HostedCommandOutcome? outcome;
}
