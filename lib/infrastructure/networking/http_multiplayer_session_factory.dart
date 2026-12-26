import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../game_engine/game_engine.dart';
import 'crypto_helpers.dart';
import 'http_rendezvous_service.dart';
import 'inbound_gate.dart';
import 'join_grant_store.dart';
import 'lan_host_server.dart';
import 'message_framer.dart';
import 'peer_link.dart';
import 'protocol.dart';
import 'relay_client.dart';
import 'relay_service.dart';
import 'secure_channel.dart';
import 'serialization.dart';

/// Default rendezvous service base URL for local development.
const String _defaultRendezvousBaseUrl = 'http://127.0.0.1:8080';

/// How long an approved grant is held before the joiner must connect.
const Duration _grantTtl = Duration(seconds: 30);

/// Timeout for the SecureByteLink server-side handshake.
const Duration _serverHandshakeTimeout = Duration(seconds: 10);

/// Timeout for the SecureByteLink client-side handshake.
const Duration _clientHandshakeTimeout = Duration(seconds: 10);

/// Timeout for waiting on a protocol response from the host.
const Duration _protocolRequestTimeout = Duration(seconds: 8);

/// A [JoinGrantResolver] that captures the last claimed grant so the inbound
/// gate can read the display name after a successful server handshake.
class _GrantCapturingResolver implements JoinGrantResolver {
  _GrantCapturingResolver(this._store);

  final AtomicJoinGrantStore _store;
  JoinGrant? _lastClaimed;

  @override
  JoinGrant? claimJoinGrant(String grantId, DateTime now) {
    _lastClaimed = _store.claimJoinGrant(grantId, now);
    return _lastClaimed;
  }

  @override
  JoinGrant? resolveJoinGrant(String grantId) =>
      _store.resolveJoinGrant(grantId);

  @override
  void consumeJoinGrant(String grantId) => _store.consumeJoinGrant(grantId);

  @override
  void recordJoinGrantFailure(String grantId) =>
      _store.recordJoinGrantFailure(grantId);

  /// Removes and returns the last claimed grant, or `null` if none has been
  /// claimed since the last call.
  JoinGrant? popLastClaimed() {
    final grant = _lastClaimed;
    _lastClaimed = null;
    return grant;
  }
}

/// Defers [HostIdentity] generation until the first inbound connection, so the
/// factory's synchronous [createHost] can work despite async key generation.
class _DeferredInboundGate implements InboundConnectionGate {
  _DeferredInboundGate(this._identityFuture, this._grants);

  final Future<HostIdentity> _identityFuture;
  final _GrantCapturingResolver _grants;
  void Function(String displayName)? _onAuthorized;

  void setOnAuthorized(void Function(String displayName) callback) =>
      _onAuthorized = callback;

  HostIdentity? _identity;
  InboundConnectionGate? _gate;

  @override
  Future<InboundAuthorization?> authorize(Socket socket) async {
    _identity ??= await _identityFuture;
    _gate ??= _OnlineInboundGate(
      identity: _identity!,
      grants: _grants,
      onAuthorized: _onAuthorized ?? (_) {},
    );
    return _gate!.authorize(socket);
  }

  @override
  Future<InboundAuthorization?> authorizeLink(ByteLink link) async {
    _identity ??= await _identityFuture;
    _gate ??= _OnlineInboundGate(
      identity: _identity!,
      grants: _grants,
      onAuthorized: _onAuthorized ?? (_) {},
    );
    return _gate!.authorizeLink(link);
  }
}

/// Inbound connection gate that authenticates sockets via [SecureByteLink]
/// server handshake and reports the authorized display name.
class _OnlineInboundGate implements InboundConnectionGate {
  _OnlineInboundGate({
    required this._identity,
    required this._grants,
    required this._onAuthorized,
  });

  final HostIdentity _identity;
  final _GrantCapturingResolver _grants;
  final void Function(String displayName) _onAuthorized;

  @override
  Future<InboundAuthorization?> authorize(Socket socket) async {
    try {
      final link = await SecureByteLink.acceptServer(
        socket: socket,
        identity: _identity,
        grants: _grants,
        now: DateTime.now,
        timeout: _serverHandshakeTimeout,
      );
      final grant = _grants.popLastClaimed();
      if (grant == null) {
        await link.close();
        return null;
      }
      _onAuthorized(grant.displayName);
      return InboundAuthorization(displayName: grant.displayName, link: link);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<InboundAuthorization?> authorizeLink(ByteLink link) async {
    try {
      final secure = await SecureByteLink.acceptServerLink(
        link: link,
        identity: _identity,
        grants: _grants,
        now: DateTime.now,
        timeout: _serverHandshakeTimeout,
      );
      final grant = _grants.popLastClaimed();
      if (grant == null) {
        await secure.close();
        return null;
      }
      _onAuthorized(grant.displayName);
      return InboundAuthorization(displayName: grant.displayName, link: secure);
    } catch (_) {
      return null;
    }
  }
}

/// One pending host approval awaiting grant claim by a connecting joiner.
class PendingApproval {
  PendingApproval({
    required this.grantId,
    required this.joinSecret,
    required this.expiresAt,
  });

  final String grantId;
  final String joinSecret;
  final DateTime expiresAt;
}

/// A player-hosted private online session.
///
/// Combines a [LanHostServer] for authoritative lobby and game logic with an
/// [HttpRendezvousHostChannel] for rendezvous signaling. Inbound connections
/// are authenticated through a [SecureByteLink] server handshake gated by
/// single-use join grants issued via the rendezvous service.
class HttpOnlineMultiplayerHostSession implements OnlineMultiplayerHostSession {
  HttpOnlineMultiplayerHostSession._wired({
    required this.config,
    required this._hostChannel,
    required this._hostServer,
    required this._grants,
    required this._identityFuture,
    required this._gate,
    required this.rendezvousBaseUrl,
  }) : _pendingApprovals = <String, PendingApproval>{} {
    _gate.setOnAuthorized(_handleAuthorized);
  }

  final OnlineHostConfig config;
  final RendezvousHostChannel _hostChannel;
  final LanHostServer _hostServer;
  final AtomicJoinGrantStore _grants;
  final Future<HostIdentity> _identityFuture;
  final _DeferredInboundGate _gate;
  final Uri rendezvousBaseUrl;
  final Map<String, PendingApproval> _pendingApprovals;

  HostIdentity? _resolvedIdentity;
  final StreamController<OnlineHostSnapshot> _snapshotController =
      StreamController<OnlineHostSnapshot>.broadcast();
  OnlineHostSnapshot? _snapshot;
  bool _disposed = false;
  int _approvedOutstanding = 0;
  final Map<String, String> _displayNameByRequestId = <String, String>{};
  final Map<String, PendingJoinRequest> _pendingRequests =
      <String, PendingJoinRequest>{};

  @override
  LobbyState get lobbyState => _hostServer.lobbyState;

  @override
  GameState? get gameState => _hostServer.gameState;

  @override
  String get localPlayerId => _hostServer.localPlayerId;

  @override
  bool get isRunning => _hostServer.isRunning;

  @override
  int? get port => _hostServer.port;

  @override
  List<String> get addresses => _hostServer.addresses;

  @override
  Stream<MultiplayerEvent> get events => _hostServer.events;

  @override
  OnlineHostSnapshot get onlineSnapshot => _snapshot ?? _initialSnapshot();

  @override
  Stream<OnlineHostSnapshot> get onlineUpdates => _snapshotController.stream;

  OnlineHostSnapshot _initialSnapshot() {
    return OnlineHostSnapshot(
      invitationCode: config.invitationCode,
      expiresAt: DateTime.now().add(config.invitationTtl),
      rendezvousConnected: false,
      expired: false,
      pendingRequests: const <PendingJoinRequest>[],
      approvedOutstanding: 0,
      hostIdentityFingerprint: '',
      relayEndpoint: config.relay,
      statusMessage: null,
      errorMessage: null,
      updatedAt: DateTime.now(),
    );
  }

  Future<HostIdentity> get _identity async {
    _resolvedIdentity ??= await _identityFuture;
    return _resolvedIdentity!;
  }

  void _emitSnapshot({String? statusMessage, String? errorMessage}) {
    final now = DateTime.now();
    final connected = !_disposed;
    _snapshot = onlineSnapshot.copyWith(
      rendezvousConnected: connected,
      updatedAt: now,
      pendingRequests: _pendingRequests.values.toList(growable: false),
      statusMessage: statusMessage,
      errorMessage: errorMessage,
      approvedOutstanding: _approvedOutstanding,
    );
    if (_resolvedIdentity != null) {
      _snapshot = _snapshot!.copyWith(
        hostIdentityFingerprint: _resolvedIdentity!.fingerprint,
      );
    }
    _snapshotController.add(_snapshot!);
  }

  @override
  Future<MultiplayerOperationResult> start() async {
    final identity = await _identity;
    final result = await _hostServer.start();
    if (!result.accepted) {
      _emitSnapshot(errorMessage: result.error?.message ?? result.message);
      return result;
    }

    // Build the host registration for the rendezvous service.
    final endpoints = <DirectEndpoint>[];
    if (config.advertisedDirectEndpoints.isNotEmpty) {
      endpoints.addAll(config.advertisedDirectEndpoints);
    } else {
      final boundPort = _hostServer.port;
      if (boundPort != null && boundPort > 0) {
        final loopback = DirectEndpoint('127.0.0.1', boundPort);
        endpoints.add(loopback);
        for (final address in _hostServer.addresses) {
          if (address == '127.0.0.1') continue;
          endpoints.add(DirectEndpoint(address, boundPort));
        }
      }
    }

    final registration = HostRegistration(
      sessionId: config.lobby.hostId,
      invitationCode: config.invitationCode,
      invitationTtl: config.invitationTtl,
      maxPlayers: config.lobby.maxPlayers,
      currentPlayers: 1,
      hostIdentityPublicKey: identity.publicKeyBase64,
      directEndpoints: endpoints,
      relay: config.relay,
    );

    final registered = await _hostChannel.register(registration);
    if (!registered.accepted) {
      _emitSnapshot(
        errorMessage: registered.error?.message ?? registered.message,
      );
      return registered;
    }

    // Listen for rendezvous events and update the snapshot.
    _hostChannel.events.listen(
      (event) {
        if (_disposed) return;
        switch (event) {
          case RendezvousJoinRequestedEvent(request: final request):
            _displayNameByRequestId[request.requestId] = request.displayName;
            _pendingRequests[request.requestId] = request;
            _emitSnapshot(
              statusMessage: 'Join request from ${request.displayName}.',
              errorMessage: null,
            );
          case RendezvousJoinWithdrawnEvent(requestId: final requestId):
            _pendingRequests.remove(requestId);
            _emitSnapshot(statusMessage: 'A join request was withdrawn.');
          case RendezvousInvitationExpiredEvent(message: final msg):
            _emitSnapshot(errorMessage: msg, statusMessage: null);
          case RendezvousDisconnectedEvent(message: final msg):
            _emitSnapshot(errorMessage: msg, statusMessage: null);
          case RendezvousErrorEvent(error: final error):
            _emitSnapshot(errorMessage: error.message, statusMessage: null);
        }
      },
      onError: (Object error) {
        if (_disposed) return;
        _emitSnapshot(errorMessage: error.toString());
      },
    );

    _emitSnapshot(statusMessage: 'Registered with the rendezvous service.');
    return const MultiplayerOperationResult.accepted(
      'Private online session started.',
    );
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(
    String actorId,
    FactionId factionId,
  ) => _hostServer.assignFaction(actorId, factionId);

  @override
  Future<MultiplayerOperationResult> setReady(String actorId, bool ready) =>
      _hostServer.setReady(actorId, ready);

  @override
  Future<MultiplayerOperationResult> updateSettings(
    String actorId,
    LobbySettings settings,
  ) => _hostServer.updateSettings(actorId, settings);

  @override
  Future<MultiplayerOperationResult> removePlayer(
    String actorId,
    String playerId,
  ) => _hostServer.removePlayer(actorId, playerId);

  @override
  Future<MultiplayerGameStartResult> startGame(String actorId) =>
      _hostServer.startGame(actorId);

  @override
  Future<MultiplayerOperationResult> closeLobby(String actorId) =>
      _hostServer.closeLobby(actorId);

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    String actorId,
    GameCommandRequest request,
  ) => _hostServer.submitGameCommand(actorId, request);

  /// The inbound connection gate used by [LanHostServer] to authenticate
  /// direct and relay connections through [SecureByteLink].
  InboundConnectionGate get inboundGate => _gate;

  void _handleAuthorized(String displayName) {
    _approvedOutstanding = (_approvedOutstanding - 1).clamp(0, 100);
    _emitSnapshot(statusMessage: '$displayName connected.');
  }

  @override
  Future<MultiplayerOperationResult> approveJoinRequest(
    String requestId,
  ) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The session has been disposed.',
      );
    }

    final joinSecretBytes = secureRandomBytes(32);
    final joinSecret = base64Url.encode(joinSecretBytes);
    var displayName = _displayNameByRequestId[requestId] ?? '';
    if (displayName.isEmpty) {
      displayName = await _fetchDisplayName(requestId);
      _displayNameByRequestId[requestId] = displayName;
    }
    final grant = JoinGrant(
      grantId: requestId,
      sessionId: config.lobby.hostId,
      displayName: displayName,
      joinSecret: joinSecretBytes,
      expiresAt: DateTime.now().add(_grantTtl),
    );

    final staged = _grants.stageGrant(grant);
    if (!staged) {
      return MultiplayerOperationResult.rejected(
        NetworkError(
          NetworkErrorCode.internalError,
          'Failed to stage join grant.',
        ),
      );
    }

    _pendingApprovals[requestId] = PendingApproval(
      grantId: requestId,
      joinSecret: joinSecret,
      expiresAt: grant.expiresAt,
    );
    _approvedOutstanding++;
    _pendingRequests.remove(requestId);

    RelayChannelGrant? relayChannel;
    if (config.relay != null) {
      final channelId = RelayChannelGenerator.generateChannelId();
      final joinToken = RelayChannelGenerator.generateJoinToken();
      try {
        final hostLink = await RelayConnection.openHost(
          endpoint: config.relay!,
          channelId: channelId,
          joinToken: joinToken,
          timeout: config.relayConnectTimeout,
        );
        relayChannel = RelayChannelGrant(
          channelId: channelId,
          joinToken: joinToken,
        );
        unawaited(
          _hostServer.acceptPeerLink(hostLink, _gate).catchError((_) {}),
        );
        unawaited(
          Future<void>.delayed(config.grantTtl + const Duration(seconds: 5))
              .then((_) {
                try {
                  hostLink.destroy();
                } catch (_) {}
              }),
        );
      } catch (_) {
        // Relay unavailable: the joiner can still connect directly if possible.
        relayChannel = null;
      }
    }

    final approval = await _hostChannel.approve(
      requestId,
      ApprovalGrant(
        requestId: requestId,
        joinSecret: joinSecret,
        relayChannel: relayChannel,
      ),
    );

    if (!approval.accepted) {
      _pendingApprovals.remove(requestId);
      _approvedOutstanding = (_approvedOutstanding - 1).clamp(0, 100);
      _grants.consumeJoinGrant(requestId);
      _emitSnapshot(errorMessage: approval.error?.message ?? approval.message);
      return approval;
    }

    _emitSnapshot(statusMessage: 'Join request approved.');
    return approval;
  }

  /// Resolves the display name for a pending join request from the backend,
  /// falling back to the locally cached value. This avoids relying on rendezvous
  /// poll timing so the staged grant always carries the correct name.
  Future<String> _fetchDisplayName(String requestId) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      final baseUrl = rendezvousBaseUrl.toString();
      final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
      final request = await client.getUrl(
        Uri.parse(
          '$base'
          'v1/sessions/${config.lobby.hostId}/join-requests',
        ),
      );
      final response = await request.close();
      final body = jsonDecode(
        await utf8.decoder.bind(response).join(),
      ) as Map<String, dynamic>;
      final requests = body['requests'] as List? ?? const <dynamic>[];
      for (final raw in requests) {
        if (raw is Map && raw['requestId'] == requestId) {
          return raw['displayName'] as String? ?? '';
        }
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  @override
  Future<MultiplayerOperationResult> rejectJoinRequest(String requestId) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The session has been disposed.',
      );
    }

    _pendingApprovals.remove(requestId);
    _pendingRequests.remove(requestId);
    final rejection = await _hostChannel.reject(requestId);
    if (rejection.accepted) {
      _approvedOutstanding = (_approvedOutstanding - 1).clamp(0, 100);
      _emitSnapshot(statusMessage: 'Join request rejected.');
    } else {
      _emitSnapshot(
        errorMessage: rejection.error?.message ?? rejection.message,
      );
    }
    return rejection;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _hostChannel.close();
    await _hostServer.dispose();
    await _snapshotController.close();
  }
}

/// A client session that joins a private online game by invitation code.
///
/// Resolves the code through the HTTP rendezvous service, waits for host
/// approval, then establishes an authenticated [SecureByteLink] connection to
/// the host and runs the lobby/game protocol over it.
class HttpOnlineMultiplayerClientSession
    implements OnlineMultiplayerClientSession {
  HttpOnlineMultiplayerClientSession({
    required this.config,
    required this._joinChannel,
  });

  final OnlineClientConfig config;
  final RendezvousJoinChannel _joinChannel;

  final StreamController<OnlineClientStatus> _statusController =
      StreamController<OnlineClientStatus>.broadcast();
  final StreamController<MultiplayerEvent> _eventsController =
      StreamController<MultiplayerEvent>.broadcast();
  OnlineClientStatus? _status;
  bool _disposed = false;
  SecureByteLink? _link;
  final MessageFramer _inFramer = MessageFramer();
  String? _localPlayerId;
  LobbyState? _lobbyState;
  GameState? _gameState;
  OnlineConnectionRoute? _route;
  final Map<String, Completer<MultiplayerOperationResult>> _pending =
      <String, Completer<MultiplayerOperationResult>>{};
  bool _closing = false;

  @override
  String? get localPlayerId => _localPlayerId;

  @override
  LobbyState? get lobbyState => _lobbyState;

  @override
  GameState? get gameState => _gameState;

  @override
  bool get isConnected => _link != null && !_closing;

  @override
  String? get remoteHost => null;

  @override
  int? get remotePort => null;

  @override
  Stream<MultiplayerEvent> get events => _eventsController.stream;

  @override
  OnlineClientStatus get onlineStatus => _status ?? _initialStatus();

  @override
  Stream<OnlineClientStatus> get onlineUpdates => _statusController.stream;

  @override
  OnlineConnectionRoute? get route => _route;

  OnlineClientStatus _initialStatus() {
    return const OnlineClientStatus(
      stage: OnlineConnectionStage.idle,
      message: 'Idle.',
    );
  }

  void _emitStatus({
    OnlineConnectionStage? stage,
    String? message,
    OnlineConnectionRoute? route,
    String? hostIdentityFingerprint,
  }) {
    if (_disposed) return;
    final current = _status ?? _initialStatus();
    _status = OnlineClientStatus(
      stage: stage ?? current.stage,
      message: message ?? current.message,
      route: route ?? current.route,
      hostIdentityFingerprint:
          hostIdentityFingerprint ?? current.hostIdentityFingerprint,
    );
    _statusController.add(_status!);
  }

  @override
  Future<MultiplayerOperationResult> joinWithInvitation({
    required String invitationCode,
    required String displayName,
  }) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'This client session has been disposed.',
      );
    }
    if (isConnected) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.invalidMessage,
        'This client is already connected.',
      );
    }

    _emitStatus(
      stage: OnlineConnectionStage.validatingCode,
      message: 'Validating the invitation code.',
    );

    final decision = await _joinChannel.requestJoin(
      code: invitationCode,
      displayName: displayName,
    );

    if (!decision.approved) {
      final error = decision.error!;
      _emitStatus(stage: OnlineConnectionStage.failed, message: error.message);
      return MultiplayerOperationResult.rejected(error);
    }

    final joinSecretB64 = decision.joinSecret!;
    final joinSecretBytes = base64Url.decode(joinSecretB64);
    final hostIdentityB64 = decision.hostIdentityPublicKey!;
    final hostIdentityBytes = base64Url.decode(hostIdentityB64);
    final endpoints = decision.directEndpoints;

    _emitStatus(
      stage: OnlineConnectionStage.connectingDirect,
      message: 'Connecting to the host.',
    );

    // Try direct endpoints in order.
    SecureByteLink? link;
    for (final endpoint in endpoints) {
      try {
        final socket = await Socket.connect(
          endpoint.host,
          endpoint.port,
          timeout: config.directConnectTimeout,
        );
        socket.setOption(SocketOption.tcpNoDelay, true);
        link = await SecureByteLink.connectClient(
          socket: socket,
          grantId: decision.requestId!,
          joinSecret: joinSecretBytes,
          hostIdentityPublicKey: hostIdentityBytes,
          expectedFingerprint: decision.hostIdentityFingerprint,
          timeout: _clientHandshakeTimeout,
        );
        _route = OnlineConnectionRoute.directTcp;
        break;
      } catch (_) {
        continue;
      }
    }

    if (link == null && decision.relay != null) {
      _emitStatus(
        stage: OnlineConnectionStage.connectingRelay,
        message: 'Connecting through the relay.',
      );
      try {
        final relayLink = await RelayConnection.attachJoiner(
          endpoint: decision.relay!.endpoint,
          channelId: decision.relay!.channelId,
          joinToken: decision.relay!.joinToken,
          timeout: config.relayConnectTimeout,
        );
        link = await SecureByteLink.connectClientLink(
          link: relayLink,
          grantId: decision.requestId!,
          joinSecret: joinSecretBytes,
          hostIdentityPublicKey: hostIdentityBytes,
          expectedFingerprint: decision.hostIdentityFingerprint,
          timeout: _clientHandshakeTimeout,
        );
        _route = OnlineConnectionRoute.relay;
      } catch (error) {
        _emitStatus(
          stage: OnlineConnectionStage.failed,
          message: 'Could not connect to the host or relay: $error',
        );
        return MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.connectionFailed,
          'Could not connect to the host or relay.',
        );
      }
    }

    if (link == null) {
      _emitStatus(
        stage: OnlineConnectionStage.failed,
        message: 'Could not connect to any host endpoint.',
      );
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Could not connect to any host endpoint.',
      );
    }

    _link = link;
    _closing = false;

    // Listen for incoming protocol messages (framed by the host).
    link.incoming.listen(
      (data) {
        try {
          for (final frame in _inFramer.addChunk(data)) {
            _onProtocolData(frame);
          }
        } on FrameFormatException {
          _onLinkError();
        }
      },
      onError: (Object error, StackTrace _) => _onLinkError(error),
      onDone: () => _onLinkClosed(),
      cancelOnError: true,
    );

    // Send the hello message over the encrypted link.
    final hello = ProtocolMessage.create(
      type: ProtocolMessageType.hello,
      payload: <String, Object?>{'displayName': displayName},
    );
    final helloBytes = ProtocolCodec.encode(hello);
    link.add(MessageFramer.encodeFrame(helloBytes));
    await link.flush();

    _emitStatus(
      stage: OnlineConnectionStage.authenticating,
      message: 'Authenticating with the host.',
      route: _route,
      hostIdentityFingerprint: decision.hostIdentityFingerprint,
    );

    // Wait for the welcome message.
    final welcomeCompleter = Completer<MultiplayerOperationResult>();
    final welcomeId = hello.messageId;
    _pending[welcomeId] = welcomeCompleter;

    try {
      final result = await welcomeCompleter.future.timeout(
        config.handshakeTimeout,
        onTimeout: () {
          _pending.remove(welcomeId);
          _emitStatus(
            stage: OnlineConnectionStage.failed,
            message: 'The host did not answer the join request in time.',
          );
          return MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.timeout,
            'The host did not answer the join request in time.',
          );
        },
      );
      _pending.remove(welcomeId);
      _emitStatus(
        stage: OnlineConnectionStage.connected,
        message: 'Connected to the host.',
      );
      return result;
    } catch (error) {
      _pending.remove(welcomeId);
      _emitStatus(
        stage: OnlineConnectionStage.failed,
        message: 'Connection failed: $error',
      );
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Connection failed: $error',
      );
    }
  }

  void _onProtocolData(Uint8List data) {
    if (_disposed || _closing) return;
    final ProtocolMessage message;
    try {
      message = ProtocolCodec.decode(data);
    } on ProtocolException catch (error) {
      _onLinkError(error);
      return;
    }
    try {
      _handleProtocolMessage(message);
    } on FormatException catch (error) {
      _onLinkError(error);
    }
  }

  void _handleProtocolMessage(ProtocolMessage message) {
    if (message.type == ProtocolMessageType.welcome) {
      final completer = _pending.remove(message.replyTo ?? message.messageId);
      final playerId = message.payload['playerId'] as String?;
      final lobbyJson = message.payload['lobbyState'];
      if (playerId == null || playerId.isEmpty) {
        throw const FormatException('welcome is missing a player id.');
      }
      final lobby = LobbyCodec.fromJson(lobbyJson);
      _localPlayerId = playerId;
      _lobbyState = lobby;
      completer?.complete(
        const MultiplayerOperationResult.accepted('Welcome from host.'),
      );
      _emitStatus(
        stage: OnlineConnectionStage.joiningLobby,
        message: 'Joined the lobby.',
      );
      _eventsController.add(
        ClientWelcomeEvent(playerId: playerId, lobbyState: lobby),
      );
      return;
    }
    if (message.type == ProtocolMessageType.lobbyState) {
      final lobby = LobbyCodec.fromJson(message.payload['lobbyState']);
      _lobbyState = lobby;
      _eventsController.add(LobbyUpdatedEvent(lobby));
      return;
    }
    if (message.type == ProtocolMessageType.gameStarted) {
      final lobby = LobbyCodec.fromJson(message.payload['lobbyState']);
      final game = GameStateCodec.fromJson(message.payload['gameState']);
      _lobbyState = lobby;
      _gameState = game;
      _eventsController.add(
        GameStartedEvent(lobbyState: lobby, gameState: game),
      );
      return;
    }
    if (message.type == ProtocolMessageType.gameState) {
      final game = GameStateCodec.fromJson(message.payload['gameState']);
      _gameState = game;
      _eventsController.add(GameUpdatedEvent(game));
      return;
    }
    if (message.type == ProtocolMessageType.commandResult) {
      final key = message.replyTo;
      final completer = key == null ? null : _pending.remove(key);
      if (completer == null || completer.isCompleted) return;
      final accepted = message.payload['accepted'] == true;
      final rawMessage = message.payload['message'];
      final text = rawMessage is String ? rawMessage : '';
      if (accepted) {
        completer.complete(MultiplayerOperationResult.accepted(text));
      } else {
        final error = message.payload.containsKey('error')
            ? networkErrorFromPayload(
                message.payload['error'],
                fallback: text.isEmpty
                    ? 'The host rejected the request.'
                    : text,
              )
            : NetworkError(
                NetworkErrorCode.invalidCommand,
                text.isEmpty ? 'The host rejected the request.' : text,
              );
        completer.complete(MultiplayerOperationResult.rejected(error));
      }
      return;
    }
    if (message.type == ProtocolMessageType.error) {
      final error = networkErrorFromPayload(
        message.payload,
        fallback: 'The host reported an error.',
      );
      final key = message.replyTo;
      final completer = key == null ? null : _pending.remove(key);
      if (completer != null && !completer.isCompleted) {
        completer.complete(MultiplayerOperationResult.rejected(error));
      } else {
        _emitStatus(
          stage: OnlineConnectionStage.failed,
          message: error.message,
        );
        _emitEvent(MultiplayerErrorEvent(error));
      }
      return;
    }
    if (message.type == ProtocolMessageType.sessionEnded) {
      final endedMessage =
          message.payload['message'] as String? ?? 'The session ended.';
      final byHost = message.payload['byHost'] == true;
      _closing = true;
      _emitStatus(stage: OnlineConnectionStage.failed, message: endedMessage);
      _emitEvent(
        SessionEndedEvent(
          message: endedMessage,
          byHost: byHost,
          connectionLost: false,
        ),
      );
      _completeAllPending(
        NetworkError(
          byHost
              ? NetworkErrorCode.hostClosed
              : NetworkErrorCode.connectionLost,
          endedMessage,
        ),
      );
      final link = _link;
      _link = null;
      if (link != null) {
        unawaited(link.close().catchError((Object _) {}));
      }
    }
  }

  void _emitEvent(MultiplayerEvent event) {
    if (_disposed || _eventsController.isClosed) return;
    _eventsController.add(event);
  }

  void _onLinkError([Object? error]) {
    if (_disposed || _closing) return;
    _closing = true;
    final detail = error == null
        ? 'Connection to the host was lost.'
        : 'Connection to the host was lost: $error';
    _emitStatus(stage: OnlineConnectionStage.failed, message: detail);
    _emitEvent(
      MultiplayerErrorEvent(
        NetworkError(NetworkErrorCode.connectionLost, detail),
      ),
    );
    _emitEvent(
      SessionEndedEvent(message: detail, byHost: false, connectionLost: true),
    );
    _completeAllPending(NetworkError(NetworkErrorCode.connectionLost, detail));
  }

  void _onLinkClosed() {
    if (_disposed || _closing) return;
    _closing = true;
    const detail = 'Connection to the host was closed.';
    _emitStatus(stage: OnlineConnectionStage.failed, message: detail);
    _emitEvent(
      const SessionEndedEvent(
        message: detail,
        byHost: false,
        connectionLost: true,
      ),
    );
    _completeAllPending(
      const NetworkError(NetworkErrorCode.connectionLost, detail),
    );
  }

  Future<MultiplayerOperationResult> _request(
    ProtocolMessageType type,
    Map<String, Object?> payload,
  ) async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'This client session has been disposed.',
      );
    }
    if (_link == null || !isConnected) {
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
    final bytes = ProtocolCodec.encode(message);
    _link!.add(MessageFramer.encodeFrame(bytes));
    await _link!.flush();
    try {
      return await completer.future.timeout(
        _protocolRequestTimeout,
        onTimeout: () {
          _pending.remove(message.messageId);
          return MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.timeout,
            'The host did not respond in time.',
          );
        },
      );
    } catch (error) {
      _pending.remove(message.messageId);
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Request failed: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(FactionId factionId) =>
      _request(ProtocolMessageType.assignFaction, <String, Object?>{
        'factionId': factionId.name,
      });

  @override
  Future<MultiplayerOperationResult> setReady(bool ready) =>
      _request(ProtocolMessageType.setReady, <String, Object?>{'ready': ready});

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    GameCommandRequest request,
  ) {
    return _request(ProtocolMessageType.gameCommand, request.toJson());
  }

  void _completeAllPending(NetworkError error) {
    for (final completer in _pending.values.toList()) {
      if (!completer.isCompleted) {
        completer.complete(MultiplayerOperationResult.rejected(error));
      }
    }
    _pending.clear();
  }

  @override
  Future<void> disconnect() async {
    if (_disposed && _link == null) return;
    final wasConnected = isConnected;
    _closing = true;
    _completeAllPending(
      const NetworkError(NetworkErrorCode.connectionLost, 'Disconnected.'),
    );
    final link = _link;
    _link = null;
    if (link != null) {
      try {
        await link.close();
      } catch (_) {}
    }
    if (wasConnected) {
      _emitStatus(
        stage: OnlineConnectionStage.failed,
        message: 'Disconnected from the host.',
      );
      _emitEvent(
        const SessionEndedEvent(
          message: 'Disconnected from the host.',
          byHost: false,
          connectionLost: false,
        ),
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await _eventsController.close();
    await _statusController.close();
  }

  @override
  Future<MultiplayerOperationResult> connect({
    required String host,
    required int port,
    required String displayName,
  }) async {
    return MultiplayerOperationResult.rejectedMessage(
      NetworkErrorCode.invalidMessage,
      'Use joinWithInvitation for online sessions instead of connect.',
    );
  }

  @override
  Future<void> cancelPendingJoin() async {
    await _joinChannel.cancel();
    _emitStatus(
      stage: OnlineConnectionStage.cancelled,
      message: 'Join request cancelled.',
    );
  }
}

/// Online [OnlineMultiplayerSessionFactory] backed by HTTP rendezvous
/// channels and [LanHostServer] for authoritative game logic.
class HttpOnlineMultiplayerSessionFactory
    implements OnlineMultiplayerSessionFactory {
  HttpOnlineMultiplayerSessionFactory({String? rendezvousBaseUrl})
    : _baseUrl = Uri.parse(rendezvousBaseUrl ?? _defaultRendezvousBaseUrl);

  final Uri _baseUrl;

  @override
  OnlineMultiplayerHostSession createHost(OnlineHostConfig config) {
    final identityFuture = HostIdentity.generate();
    final grants = AtomicJoinGrantStore();
    final resolver = _GrantCapturingResolver(grants);
    final endpoint = ServiceEndpoint(_baseUrl.host, _baseUrl.port);
    final factory = HttpRendezvousClientFactory(_baseUrl);
    final hostChannel = factory.createHostChannel(endpoint);
    final gate = _DeferredInboundGate(identityFuture, resolver);
    final hostServer = LanHostServer(
      config: config.lobby,
      requestedPort: config.directPort,
      inboundGate: gate,
      helloTimeout: config.handshakeTimeout,
    );
    return HttpOnlineMultiplayerHostSession._wired(
      config: config,
      hostChannel: hostChannel,
      hostServer: hostServer,
      grants: grants,
      identityFuture: identityFuture,
      gate: gate,
      rendezvousBaseUrl: _baseUrl,
    );
  }

  @override
  OnlineMultiplayerClientSession createClient(OnlineClientConfig config) {
    final endpoint = ServiceEndpoint(_baseUrl.host, _baseUrl.port);
    final factory = HttpRendezvousClientFactory(_baseUrl);
    final joinChannel = factory.createJoinChannel(endpoint);
    return HttpOnlineMultiplayerClientSession(
      config: config,
      joinChannel: joinChannel,
    );
  }
}
