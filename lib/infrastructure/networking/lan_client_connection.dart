import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../game_engine/game_engine.dart';
import 'message_framer.dart';
import 'protocol.dart';
import 'serialization.dart';

/// TCP client connection from a joining PC to a player-hosted LAN lobby.
///
/// The client only sends intent messages (`hello`, faction/readiness requests,
/// and game commands). It never sends player identity, state snapshots or
/// resources: the host binds a server-generated id to this socket and sends
/// the authoritative lobby and game state back.
class LanClientConnection implements MultiplayerClientSession {
  LanClientConnection({
    this.connectTimeout = const Duration(seconds: 6),
    this.requestTimeout = const Duration(seconds: 8),
  });

  final Duration connectTimeout;
  final Duration requestTimeout;

  final StreamController<MultiplayerEvent> _events =
      StreamController<MultiplayerEvent>.broadcast(sync: true);
  final Map<String, Completer<MultiplayerOperationResult>> _pending =
      <String, Completer<MultiplayerOperationResult>>{};
  final MessageFramer _framer = MessageFramer();

  Socket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  Completer<MultiplayerOperationResult>? _welcomeCompleter;
  String? _helloMessageId;
  String? _localPlayerId;
  LobbyState? _lobbyState;
  GameState? _gameState;
  String? _remoteHost;
  int? _remotePort;
  DateTime _connectedAt = DateTime.now();
  bool _connected = false;
  bool _closing = false;
  bool _endedReceived = false;
  bool _disposed = false;

  @override
  String? get localPlayerId => _localPlayerId;

  @override
  LobbyState? get lobbyState => _lobbyState;

  @override
  GameState? get gameState => _gameState;

  @override
  bool get isConnected => _connected;

  @override
  String? get remoteHost => _remoteHost;

  @override
  int? get remotePort => _remotePort;

  @override
  Stream<MultiplayerEvent> get events => _events.stream;

  @override
  Future<MultiplayerOperationResult> connect({
    required String host,
    required int port,
    required String displayName,
  }) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'This client connection has been disposed.',
      );
    }
    if (_socket != null || _connected) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.invalidMessage,
        'This client is already connected.',
      );
    }
    // A previous attempt may have failed or ended; allow a fresh handshake.
    _closing = false;
    _endedReceived = false;
    final address = host.trim();
    final name = displayName.trim();
    if (address.isEmpty) {
      return _failConnect(
        NetworkErrorCode.connectionFailed,
        'Enter the host\'s IP address.',
      );
    }
    if (port < 1 || port > 65535) {
      return _failConnect(
        NetworkErrorCode.connectionFailed,
        'Port must be a whole number between 1 and 65535.',
      );
    }
    if (name.isEmpty || name.length > 40) {
      return _failConnect(
        NetworkErrorCode.invalidPlayerProfile,
        'Enter a ruler name between 1 and 40 characters.',
      );
    }
    _remoteHost = address;
    _remotePort = port;
    final Socket socket;
    try {
      socket = await Socket.connect(address, port, timeout: connectTimeout);
    } on TimeoutException {
      return _failConnect(
        NetworkErrorCode.timeout,
        'Timed out connecting to $address:$port. Both PCs must be on the same '
        'reachable local network and Windows Firewall may need to allow the '
        'host.',
      );
    } on SocketException catch (error) {
      return _failConnect(
        NetworkErrorCode.connectionFailed,
        _connectErrorMessage(address, port, error),
      );
    } catch (error) {
      return _failConnect(
        NetworkErrorCode.connectionFailed,
        'Could not connect to $address:$port: $error',
      );
    }
    if (_disposed || _closing) {
      socket.destroy();
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Connection attempt was cancelled.',
      );
    }
    _socket = socket;
    _connectedAt = DateTime.now();
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional socket option; ignore unsupported platforms.
    }
    _framer.reset();
    final welcomeCompleter = Completer<MultiplayerOperationResult>();
    _welcomeCompleter = welcomeCompleter;
    final hello = ProtocolMessage.create(
      type: ProtocolMessageType.hello,
      payload: <String, Object?>{'displayName': name},
    );
    _helloMessageId = hello.messageId;
    _subscription = socket.listen(
      _onData,
      onError: (Object _, StackTrace _) =>
          _onSocketClosed('Connection to the host was lost.'),
      onDone: () {
        if (DateTime.now().difference(_connectedAt) <
            const Duration(seconds: 2)) {
          return;
        }
        _onSocketClosed('Connection to the host was lost.');
      },
      cancelOnError: true,
    );
    _sendRaw(hello);
    try {
      final result = await welcomeCompleter.future.timeout(
        connectTimeout,
        onTimeout: () {
          final timeoutResult = MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.timeout,
            'The host did not answer the join request in time.',
          );
          _finishFailedConnection(timeoutResult.error!);
          return timeoutResult;
        },
      );
      _welcomeCompleter = null;
      await Future<void>.delayed(Duration.zero);
      return result;
    } catch (error) {
      _welcomeCompleter = null;
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Connection failed: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(FactionId factionId) {
    return _request(ProtocolMessageType.assignFaction, <String, Object?>{
      'factionId': factionId.name,
    });
  }

  @override
  Future<MultiplayerOperationResult> setReady(bool ready) {
    return _request(ProtocolMessageType.setReady, <String, Object?>{
      'ready': ready,
    });
  }

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    GameCommandRequest request,
  ) {
    return _request(ProtocolMessageType.gameCommand, request.toJson());
  }

  @override
  Future<void> disconnect() async {
    if (_disposed && _socket == null) return;
    final wasConnected = _connected;
    _closing = true;
    _connected = false;
    final welcome = _welcomeCompleter;
    _welcomeCompleter = null;
    if (welcome != null && !welcome.isCompleted) {
      welcome.complete(
        MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.connectionLost,
          'Disconnected.',
        ),
      );
    }
    _completePending(
      const NetworkError(NetworkErrorCode.connectionLost, 'Disconnected.'),
    );
    if (wasConnected && _socket != null) {
      try {
        final leave = ProtocolMessage.create(
          type: ProtocolMessageType.leaveLobby,
          sessionId: _lobbyState?.lobbyId,
        );
        _socket!.add(MessageFramer.encodeFrame(ProtocolCodec.encode(leave)));
        await _socket!.flush().timeout(const Duration(milliseconds: 300));
      } catch (_) {
        // Best-effort leave notification before closing the socket.
      }
    }
    await _closeSocket();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    await disconnect();
    _disposed = true;
    await _events.close();
  }

  // ---------------------------------------------------------------------
  // Outgoing

  Future<MultiplayerOperationResult> _request(
    ProtocolMessageType type,
    Map<String, Object?> payload,
  ) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'This client connection has been disposed.',
      );
    }
    final socket = _socket;
    if (!_connected || socket == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to a host.',
      );
    }
    final message = ProtocolMessage.create(
      type: type,
      sessionId: _lobbyState?.lobbyId,
      payload: payload,
    );
    final completer = Completer<MultiplayerOperationResult>();
    _pending[message.messageId] = completer;
    final sent = _sendRaw(message);
    if (!sent) {
      _pending.remove(message.messageId);
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Could not send the request to the host.',
      );
    }
    try {
      return await completer.future.timeout(
        requestTimeout,
        onTimeout: () {
          _pending.remove(message.messageId);
          return MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.timeout,
            'The host did not respond to the request in time.',
          );
        },
      );
    } catch (error) {
      _pending.remove(message.messageId);
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The connection was lost: $error',
      );
    }
  }

  bool _sendRaw(ProtocolMessage message) {
    final socket = _socket;
    if (socket == null) return false;
    try {
      socket.add(MessageFramer.encodeFrame(ProtocolCodec.encode(message)));
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Incoming

  void _onData(Uint8List data) {
    if (_disposed || _closing) return;
    final List<Uint8List> frames;
    try {
      frames = _framer.addChunk(data);
    } on FrameFormatException catch (error) {
      _abortConnection(
        NetworkError(NetworkErrorCode.protocolError, error.message),
      );
      return;
    }
    for (final frame in frames) {
      if (_disposed || _closing) break;
      _handleFrame(frame);
    }
  }

  void _handleFrame(Uint8List frame) {
    final ProtocolMessage message;
    try {
      message = ProtocolCodec.decode(frame);
    } on ProtocolException catch (error) {
      _abortConnection(NetworkError(error.code, error.message));
      return;
    }
    _handleMessage(message);
  }

  void _handleMessage(ProtocolMessage message) {
    switch (message.type) {
      case ProtocolMessageType.welcome:
        _handleWelcome(message);
      case ProtocolMessageType.lobbyState:
        _handleLobbyState(message);
      case ProtocolMessageType.gameStarted:
        _handleGameStarted(message);
      case ProtocolMessageType.gameState:
        _handleGameState(message);
      case ProtocolMessageType.commandResult:
        _handleCommandResult(message);
      case ProtocolMessageType.error:
        _handleError(message);
      case ProtocolMessageType.sessionEnded:
        _handleSessionEnded(message);
      case ProtocolMessageType.pong:
        return;
      case ProtocolMessageType.hello:
      case ProtocolMessageType.assignFaction:
      case ProtocolMessageType.setReady:
      case ProtocolMessageType.updateSettings:
      case ProtocolMessageType.removePlayer:
      case ProtocolMessageType.startGame:
      case ProtocolMessageType.closeLobby:
      case ProtocolMessageType.leaveLobby:
      case ProtocolMessageType.gameCommand:
      case ProtocolMessageType.ping:
        _emitError(
          NetworkError(
            NetworkErrorCode.protocolError,
            'The host sent unexpected message "${message.type.name}".',
          ),
        );
    }
  }

  void _handleWelcome(ProtocolMessage message) {
    try {
      final playerId = message.payload['playerId'];
      if (playerId is! String || playerId.trim().isEmpty) {
        throw const FormatException('welcome is missing a player id.');
      }
      final lobby = LobbyCodec.fromJson(message.payload['lobbyState']);
      if (_closing || _disposed) {
        _welcomeCompleter?.complete(
          MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.connectionLost,
            'Connection attempt was cancelled.',
          ),
        );
        _welcomeCompleter = null;
        return;
      }
      _localPlayerId = playerId;
      _lobbyState = lobby;
      _connected = true;
      _connectedAt = DateTime.now();
      _welcomeCompleter?.complete(const MultiplayerOperationResult.accepted());
      _welcomeCompleter = null;
      _events.add(ClientWelcomeEvent(playerId: playerId, lobbyState: lobby));
    } on FormatException catch (error) {
      _welcomeCompleter?.complete(
        MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.protocolError,
          error.message,
        ),
      );
      _welcomeCompleter = null;
      _abortConnection(
        NetworkError(NetworkErrorCode.protocolError, error.message),
      );
    }
  }

  void _handleLobbyState(ProtocolMessage message) {
    try {
      final state = LobbyCodec.fromJson(message.payload['lobbyState']);
      if (_lobbyState != null && state.lobbyId != _lobbyState!.lobbyId) {
        throw const FormatException('Lobby identity changed unexpectedly.');
      }
      _lobbyState = state;
      _events.add(LobbyUpdatedEvent(state));
    } on FormatException catch (error) {
      _abortConnection(
        NetworkError(NetworkErrorCode.protocolError, error.message),
      );
    }
  }

  void _handleGameStarted(ProtocolMessage message) {
    try {
      final lobby = LobbyCodec.fromJson(message.payload['lobbyState']);
      final game = GameStateCodec.fromJson(message.payload['gameState']);
      _lobbyState = lobby;
      _gameState = game;
      _events.add(GameStartedEvent(lobbyState: lobby, gameState: game));
    } on FormatException catch (error) {
      _abortConnection(
        NetworkError(NetworkErrorCode.protocolError, error.message),
      );
    }
  }

  void _handleGameState(ProtocolMessage message) {
    try {
      final game = GameStateCodec.fromJson(message.payload['gameState']);
      _gameState = game;
      _events.add(GameUpdatedEvent(game));
    } on FormatException catch (error) {
      _abortConnection(
        NetworkError(NetworkErrorCode.protocolError, error.message),
      );
    }
  }

  void _handleCommandResult(ProtocolMessage message) {
    final replyTo = message.replyTo;
    final completer = replyTo == null ? null : _pending.remove(replyTo);
    if (completer == null) return;
    final accepted = message.payload['accepted'] == true;
    final rawMessage = message.payload['message'];
    final text = rawMessage is String ? rawMessage : '';
    if (accepted) {
      completer.complete(MultiplayerOperationResult.accepted(text));
    } else {
      final error = message.payload.containsKey('error')
          ? networkErrorFromPayload(
              message.payload['error'],
              fallback: text.isEmpty ? 'The host rejected the request.' : text,
            )
          : NetworkError(
              NetworkErrorCode.invalidCommand,
              text.isEmpty ? 'The host rejected the request.' : text,
            );
      completer.complete(MultiplayerOperationResult.rejected(error));
    }
  }

  void _handleError(ProtocolMessage message) {
    final error = networkErrorFromPayload(
      message.payload,
      fallback: 'The host rejected the request.',
    );
    if (message.replyTo != null) {
      final welcome = _welcomeCompleter;
      if (message.replyTo == _helloMessageId &&
          welcome != null &&
          !welcome.isCompleted) {
        _welcomeCompleter = null;
        welcome.complete(MultiplayerOperationResult.rejected(error));
        _emitError(error);
        return;
      }
      final completer = _pending.remove(message.replyTo);
      if (completer != null && !completer.isCompleted) {
        completer.complete(MultiplayerOperationResult.rejected(error));
        return;
      }
    }
    _emitError(error);
  }

  void _handleSessionEnded(ProtocolMessage message) {
    if (_endedReceived) return;
    _endedReceived = true;
    _connected = false;
    final rawMessage = message.payload['message'];
    final text = rawMessage is String && rawMessage.isNotEmpty
        ? rawMessage
        : 'The host ended the session.';
    final byHost = message.payload['byHost'] == true;
    final error = NetworkError(
      byHost ? NetworkErrorCode.hostClosed : NetworkErrorCode.connectionLost,
      text,
    );
    _welcomeCompleter?.complete(MultiplayerOperationResult.rejected(error));
    _welcomeCompleter = null;
    _completePending(error);
    _events.add(
      SessionEndedEvent(message: text, byHost: byHost, connectionLost: false),
    );
    _closing = true;
    unawaited(_closeSocket());
  }

  void _onSocketClosed(String fallbackMessage) {
    if (_disposed) return;
    final wasConnected = _connected;
    _connected = false;
    _socket = null;
    final welcome = _welcomeCompleter;
    _welcomeCompleter = null;
    if (welcome != null && !welcome.isCompleted) {
      welcome.complete(
        MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.connectionLost,
          fallbackMessage,
        ),
      );
    }
    _completePending(
      NetworkError(NetworkErrorCode.connectionLost, fallbackMessage),
    );
    if (!_closing && !_endedReceived && wasConnected) {
      _events.add(
        SessionEndedEvent(
          message: fallbackMessage,
          byHost: false,
          connectionLost: true,
        ),
      );
    }
    _closing = true;
  }

  void _abortConnection(NetworkError error) {
    if (_disposed) return;
    final wasConnected = _connected;
    _connected = false;
    _closing = true;
    _welcomeCompleter?.complete(MultiplayerOperationResult.rejected(error));
    _welcomeCompleter = null;
    _completePending(error);
    if (!_events.isClosed) {
      _events.add(MultiplayerErrorEvent(error));
      if (wasConnected && !_endedReceived) {
        _endedReceived = true;
        _events.add(
          SessionEndedEvent(
            message: error.message,
            byHost: false,
            connectionLost: true,
          ),
        );
      }
    }
    unawaited(_closeSocket());
  }

  void _finishFailedConnection(NetworkError error) {
    _connected = false;
    _completePending(error);
    _welcomeCompleter?.complete(MultiplayerOperationResult.rejected(error));
    _welcomeCompleter = null;
    _closing = true;
    unawaited(_closeSocket());
  }

  Future<MultiplayerOperationResult> _failConnect(
    NetworkErrorCode code,
    String message,
  ) {
    final error = NetworkError(code, message);
    _emitError(error);
    return Future<MultiplayerOperationResult>.value(
      MultiplayerOperationResult.rejected(error),
    );
  }

  void _emitError(NetworkError error) {
    if (_disposed || _events.isClosed) return;
    _events.add(MultiplayerErrorEvent(error));
  }

  void _completePending(NetworkError error) {
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete(MultiplayerOperationResult.rejected(error));
      }
    }
  }

  Future<void> _closeSocket() async {
    final subscription = _subscription;
    _subscription = null;
    final socket = _socket;
    _socket = null;
    try {
      await subscription?.cancel();
    } catch (_) {
      // Ignore cancellation errors while closing.
    }
    try {
      socket?.destroy();
    } catch (_) {
      // Ignore destruction errors while closing.
    }
  }

  static String _connectErrorMessage(
    String host,
    int port,
    SocketException error,
  ) {
    final code = error.osError?.errorCode;
    if (code == 10061 || code == 111) {
      return 'The host at $host:$port refused the connection. Make sure the '
          'host has started a lobby and the port is correct.';
    }
    if (code == 11001 || code == 7) {
      return 'Could not find host "$host". Check the IP address shown on the '
          'host\'s lobby screen.';
    }
    if (code == 10060) {
      return 'Timed out connecting to $host:$port. Both PCs must be on the '
          'same reachable local network and Windows Firewall must allow the '
          'host.';
    }
    return 'Could not connect to $host:$port. Both PCs must be on the same '
        'reachable local network and Windows Firewall may need to allow '
        'Ashes of the Crown.';
  }
}
