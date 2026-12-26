import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../game_engine/game_engine.dart';
import 'control_protocol.dart';
import 'crypto_helpers.dart';

/// Wire-protocol message types between the rendezvous service and its clients.
abstract class _RendezvousMessageType {
  static const String register = 'register';
  static const String registered = 'registered';
  static const String resolve = 'resolve';
  static const String stage = 'stage';
  static const String approved = 'approved';
  static const String rejected = 'rejected';
  static const String joinRequested = 'joinRequested';
  static const String joinWithdrawn = 'joinWithdrawn';
  static const String invitationExpired = 'invitationExpired';
  static const String disconnected = 'disconnected';
  static const String error = 'error';
  static const String approve = 'approve';
  static const String reject = 'reject';
  static const String updatePresence = 'updatePresence';
  static const String close = 'close';
  static const String cancel = 'cancel';
}

/// Wire-protocol JSON field names.
abstract class _RendezvousField {
  static const String type = 'type';
  static const String sessionId = 'sessionId';
  static const String invitationCodeHash = 'invitationCodeHash';
  static const String invitationTtlSec = 'invitationTtlSec';
  static const String maxPlayers = 'maxPlayers';
  static const String currentPlayers = 'currentPlayers';
  static const String hostIdentityPublicKey = 'hostIdentityPublicKey';
  static const String directEndpoints = 'directEndpoints';
  static const String relay = 'relay';
  static const String host = 'host';
  static const String port = 'port';
  static const String expiresAt = 'expiresAt';
  static const String requestId = 'requestId';
  static const String displayName = 'displayName';
  static const String requestedAt = 'requestedAt';
  static const String reason = 'reason';
  static const String message = 'message';
  static const String grantId = 'grantId';
  static const String joinSecret = 'joinSecret';
  static const String relayChannel = 'relayChannel';
  static const String channelId = 'channelId';
  static const String joinToken = 'joinToken';
  static const String grantExpiresAt = 'grantExpiresAt';
  static const String closed = 'closed';
  static const String approvedOutstanding = 'approvedOutstanding';
  static const String stage = 'stage';
  static const String endpoint = 'endpoint';
  static const String hostIdentityFingerprint = 'hostIdentityFingerprint';
  static const String errorCode = 'errorCode';
}

/// Default port for the local development rendezvous service.
const int defaultRendezvousPort = 40501;

/// Default port for the local development relay service.
const int defaultRelayPort = 40502;

/// Maximum failed invitation-code lookups allowed per connection before the
/// service closes it (brute-force protection).
const int maxFailedLookupsPerConnection = 5;

/// Window over which failed lookup attempts are counted.
const Duration lookupRateWindow = Duration(minutes: 1);

/// How long an unresolved join request lives at the service before expiring.
const Duration pendingRequestTtl = Duration(minutes: 2);

/// Events emitted by the rendezvous service for observability and tests.
sealed class RendezvousServiceEvent {
  const RendezvousServiceEvent();
}

/// A host session was registered.
final class RendezvousServiceRegisteredEvent extends RendezvousServiceEvent {
  const RendezvousServiceRegisteredEvent(
    this.sessionId,
    this.invitationCodeHash,
  );
  final String sessionId;
  final String invitationCodeHash;
}

/// A host session was closed or expired.
final class RendezvousServiceSessionClosedEvent extends RendezvousServiceEvent {
  const RendezvousServiceSessionClosedEvent(this.sessionId, this.reason);
  final String sessionId;
  final String reason;
}

/// A join request was created at the service.
final class RendezvousServiceJoinRequestedEvent extends RendezvousServiceEvent {
  const RendezvousServiceJoinRequestedEvent(
    this.sessionId,
    this.requestId,
    this.displayName,
  );
  final String sessionId;
  final String requestId;
  final String displayName;
}

/// A join request was approved.
final class RendezvousServiceJoinApprovedEvent extends RendezvousServiceEvent {
  const RendezvousServiceJoinApprovedEvent(this.sessionId, this.requestId);
  final String sessionId;
  final String requestId;
}

/// A join request was rejected.
final class RendezvousServiceJoinRejectedEvent extends RendezvousServiceEvent {
  const RendezvousServiceJoinRejectedEvent(
    this.sessionId,
    this.requestId,
    this.reason,
  );
  final String sessionId;
  final String requestId;
  final String reason;
}

/// One player-hosted session registered with the rendezvous service.
class _HostSession {
  _HostSession({
    required this.sessionId,
    required this.invitationCodeHash,
    required this.invitationTtl,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
    required DateTime Function() now,
  }) : _now = now,
       _expiresAt = now().add(invitationTtl),
       _pendingRequests = <String, _PendingRequest>{};

  final String sessionId;
  final String invitationCodeHash;
  final Duration invitationTtl;
  final int maxPlayers;
  int currentPlayers;
  final List<int> hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;
  final ServiceEndpoint? relay;
  final DateTime Function() _now;
  final DateTime _expiresAt;
  bool closed = false;

  final Map<String, _PendingRequest> _pendingRequests;

  bool get isExpired => !_now().isBefore(_expiresAt);

  bool get isJoinable => !closed && !isExpired && currentPlayers < maxPlayers;

  HostRegistrationReceipt get receipt =>
      HostRegistrationReceipt(sessionId: sessionId, expiresAt: _expiresAt);

  /// Registers a pending join request. Returns null when the session cannot
  /// accept joins.
  _PendingRequest? addPendingRequest(
    String requestId, {
    required String displayName,
  }) {
    if (!isJoinable) return null;
    final now = _now();
    final request = _PendingRequest(
      requestId: requestId,
      displayName: displayName,
      requestedAt: now,
      expiresAt: now.add(pendingRequestTtl),
    );
    _pendingRequests[requestId] = request;
    return request;
  }

  _PendingRequest? getPendingRequest(String requestId) =>
      _pendingRequests[requestId];

  void removePendingRequest(String requestId) {
    _pendingRequests.remove(requestId);
  }

  void expireStaleRequests() {
    final now = _now();
    final stale = _pendingRequests.entries
        .where((entry) => !entry.value.expiresAt.isAfter(now))
        .map((entry) => entry.key)
        .toList();
    for (final requestId in stale) {
      _pendingRequests.remove(requestId);
    }
  }

  void close() {
    closed = true;
    for (final request in _pendingRequests.values) {
      request.joiner?.close();
    }
    _pendingRequests.clear();
  }
}

/// One pending join request at the rendezvous service.
class _PendingRequest {
  _PendingRequest({
    required this.requestId,
    required this.displayName,
    required this.requestedAt,
    required this.expiresAt,
  });

  final String requestId;
  final String displayName;
  final DateTime requestedAt;
  final DateTime expiresAt;

  /// The joiner's control connection, set when the joiner connects to resolve.
  ControlConnection? joiner;

  /// Whether the host has approved this request.
  bool approved = false;

  /// Whether this request has been resolved (approved, rejected, or withdrawn).
  bool get resolved => approved || withdrawn;

  /// Whether this request was withdrawn (cancelled or timed out before approval).
  bool withdrawn = false;
}

/// The local development rendezvous service.
///
/// Coordinates discovery and approval for private online games. It never
/// receives lobby or game state, player commands, resources, or settlements.
/// Invitation codes are stored as SHA-256 hashes; the service never sees the
/// plaintext code beyond the moment of a lookup.
///
/// This is a development service bound to loopback. It is not a public
/// endpoint and does not provide Internet multiplayer on its own.
class RendezvousService {
  RendezvousService({
    required this._port,
    DateTime Function()? now,
    this.events,
  }) : _now = now ?? DateTime.now,
       _sessions = <String, _HostSession>{},
       _codeToSession = <String, String>{};

  final int _port;
  final DateTime Function() _now;
  final StreamController<RendezvousServiceEvent>? events;

  final Map<String, _HostSession> _sessions;
  final Map<String, String> _codeToSession;

  ServerSocket? _server;
  StreamSubscription<Socket>? _acceptSubscription;
  final Set<ControlConnection> _connections = <ControlConnection>{};
  final Map<String, ControlConnection> _hostConnections =
      <String, ControlConnection>{};
  bool _running = false;
  bool _closing = false;
  int? _boundPort;

  int get port => _boundPort ?? _port;

  bool get isRunning => _running;

  /// Binds to loopback and begins accepting connections.
  Future<void> start() async {
    if (_running || _closing) return;
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _port,
      );
      _server = server;
      _boundPort = server.port;
      _running = true;
      _acceptSubscription = server.listen(
        _handleConnection,
        onError: (Object error) {
          _eventsAdd(
            RendezvousServiceSessionClosedEvent('unknown', error.toString()),
          );
        },
      );
    } on SocketException catch (error) {
      throw StateError(
        'Could not bind rendezvous service to port $_port: ${error.message}',
      );
    }
  }

  /// Stops accepting connections, closes all client connections, and releases
  /// all sessions.
  Future<void> stop() async {
    if (!_running && _connections.isEmpty) return;
    _closing = true;
    _running = false;
    await _acceptSubscription?.cancel().catchError((Object _) {});
    final connections = _connections.toList();
    _connections.clear();
    for (final connection in connections) {
      connection.destroy();
    }
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {
        // ServerSocket has no destroy; close is sufficient.
      }
    }
    for (final session in _sessions.values.toList()) {
      session.close();
    }
    _sessions.clear();
    _codeToSession.clear();
    _hostConnections.clear();
    _closing = false;
  }

  void _handleConnection(Socket socket) {
    if (!_running || _closing) {
      socket.destroy();
      return;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    final connection = ControlConnection.attach(socket);
    _connections.add(connection);
    final firstMessageCompleter = Completer<Map<String, Object?>>();
    bool identified = false;
    String? sessionId;
    bool isHost = false;

    connection.onMessage = (Map<String, Object?> message) {
      if (_closing) return;
      final type = message[_RendezvousField.type];
      if (type is! String) {
        _sendError(
          connection,
          NetworkErrorCode.invalidMessage,
          'Control message missing type.',
        );
        return;
      }

      if (!identified) {
        identified = true;
        switch (type) {
          case _RendezvousMessageType.register:
            sessionId = _handleRegister(connection, message);
            isHost = true;
            break;
          case _RendezvousMessageType.resolve:
            sessionId = _handleResolve(connection, message);
            isHost = false;
            break;
          default:
            _sendError(
              connection,
              NetworkErrorCode.invalidMessage,
              'First message must be register or resolve.',
            );
            connection.destroy();
            return;
        }
        if (sessionId == null) {
          connection.destroy();
          return;
        }
        return;
      }
      if (isHost) {
        _handleHostMessage(connection, sessionId!, type, message);
      } else {
        _handleJoinerMessage(connection, sessionId!, type, message);
      }
    };

    connection.onClosed = (Object? error) {
      _connections.remove(connection);
      _hostConnections.remove(sessionId);
      if (sessionId != null && isHost) {
        _closeHostSession(sessionId!, 'The host control connection closed.');
      } else if (sessionId != null && !isHost) {
        _withdrawJoinerRequest(sessionId!, null);
      }
      if (!firstMessageCompleter.isCompleted) {
        firstMessageCompleter.completeError(
          const SocketException('The rendezvous connection closed.'),
        );
      }
    };
  }

  // -----------------------------------------------------------------------
  // Host handling

  String? _handleRegister(
    ControlConnection connection,
    Map<String, Object?> message,
  ) {
    final sessionId = _asString(message, _RendezvousField.sessionId);
    final codeHash = _asString(message, _RendezvousField.invitationCodeHash);
    final ttlSec = _asInt(message, _RendezvousField.invitationTtlSec);
    final maxPlayers = _asInt(message, _RendezvousField.maxPlayers);
    final currentPlayers = _asInt(message, _RendezvousField.currentPlayers);
    final publicKeyB64 = _asString(
      message,
      _RendezvousField.hostIdentityPublicKey,
    );
    final endpointsJson = _asList(message, _RendezvousField.directEndpoints);
    final relayJson = message[_RendezvousField.relay];

    if (sessionId == null || sessionId.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'sessionId is required.',
      );
      return null;
    }
    if (codeHash == null || codeHash.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'invitationCodeHash is required.',
      );
      return null;
    }
    if (ttlSec == null || ttlSec <= 0) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'invitationTtlSec must be positive.',
      );
      return null;
    }
    if (maxPlayers == null || maxPlayers < 2 || maxPlayers > 8) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'maxPlayers must be between 2 and 8.',
      );
      return null;
    }
    if (currentPlayers == null ||
        currentPlayers < 1 ||
        currentPlayers > maxPlayers) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'currentPlayers must be between 1 and maxPlayers.',
      );
      return null;
    }
    final publicKeyBytes = decodeSecret(publicKeyB64);
    if (publicKeyBytes == null) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'hostIdentityPublicKey must be valid base64url.',
      );
      return null;
    }

    final directEndpoints = <DirectEndpoint>[];
    for (final entry in endpointsJson) {
      if (entry is! Map) continue;
      final host = entry[_RendezvousField.host];
      final port = entry[_RendezvousField.port];
      if (host is! String ||
          host.isEmpty ||
          port is! int ||
          port < 1 ||
          port > 65535) {
        continue;
      }
      directEndpoints.add(DirectEndpoint(host, port));
    }

    ServiceEndpoint? relay;
    if (relayJson is Map<String, Object?>) {
      final rHost = relayJson[_RendezvousField.host];
      final rPort = relayJson[_RendezvousField.port];
      if (rHost is String &&
          rHost.isNotEmpty &&
          rPort is int &&
          rPort >= 1 &&
          rPort <= 65535) {
        relay = ServiceEndpoint(rHost, rPort);
      }
    }

    if (_sessions.containsKey(sessionId)) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'A session with this sessionId is already registered.',
      );
      return null;
    }

    final ttl = Duration(seconds: ttlSec);
    final session = _HostSession(
      sessionId: sessionId,
      invitationCodeHash: codeHash,
      invitationTtl: ttl,
      maxPlayers: maxPlayers,
      currentPlayers: currentPlayers,
      hostIdentityPublicKey: publicKeyBytes,
      directEndpoints: directEndpoints,
      relay: relay,
      now: _now,
    );
    _sessions[sessionId] = session;
    _codeToSession[codeHash] = sessionId;
    _hostConnections[sessionId] = connection;

    connection.onClosed = (Object? error) {
      _connections.remove(connection);
      _closeHostSession(sessionId, 'The host control connection closed.');
    };

    _eventsAdd(RendezvousServiceRegisteredEvent(sessionId, codeHash));
    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.registered,
      _RendezvousField.sessionId: sessionId,
      _RendezvousField.expiresAt: session.receipt.expiresAt.toIso8601String(),
    });
    return sessionId;
  }

  void _handleHostMessage(
    ControlConnection connection,
    String sessionId,
    String type,
    Map<String, Object?> message,
  ) {
    final session = _sessions[sessionId];
    if (session == null || session.closed) {
      _sendError(
        connection,
        NetworkErrorCode.connectionLost,
        'The session is no longer registered.',
      );
      connection.destroy();
      return;
    }
    if (session.isExpired) {
      _closeHostSession(sessionId, 'The invitation expired.');
      _sendError(
        connection,
        NetworkErrorCode.invitationExpired,
        'The invitation expired.',
      );
      connection.destroy();
      return;
    }

    switch (type) {
      case _RendezvousMessageType.approve:
        _handleHostApprove(connection, session, message);
      case _RendezvousMessageType.reject:
        _handleHostReject(connection, session, message);
      case _RendezvousMessageType.updatePresence:
        _handleHostUpdatePresence(connection, session, message);
      case _RendezvousMessageType.close:
        _closeHostSession(sessionId, 'The host closed the session.');
        connection.send(<String, Object?>{
          _RendezvousField.type: _RendezvousMessageType.close,
        });
        connection.destroy();
      default:
        _sendError(
          connection,
          NetworkErrorCode.invalidMessage,
          'Unknown host message type "$type".',
        );
    }
  }

  void _handleHostApprove(
    ControlConnection connection,
    _HostSession session,
    Map<String, Object?> message,
  ) {
    final requestId = _asString(message, _RendezvousField.requestId);
    final grantId = _asString(message, _RendezvousField.grantId);
    final joinSecretB64 = _asString(message, _RendezvousField.joinSecret);
    final relayChannelJson = message[_RendezvousField.relayChannel];

    if (requestId == null || requestId.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'requestId is required.',
      );
      return;
    }
    final request = session.getPendingRequest(requestId);
    if (request == null || request.resolved) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'No pending join request with id "$requestId".',
      );
      return;
    }
    if (grantId == null || grantId.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'grantId is required.',
      );
      return;
    }
    final joinSecret = decodeSecret(joinSecretB64);
    if (joinSecret == null || joinSecret.length != 32) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'joinSecret must be 32 random bytes encoded as base64url.',
      );
      return;
    }

    RelayChannelGrant? relayChannel;
    if (relayChannelJson is Map) {
      final cid = relayChannelJson[_RendezvousField.channelId];
      final token = relayChannelJson[_RendezvousField.joinToken];
      if (cid is String &&
          cid.isNotEmpty &&
          token is String &&
          token.isNotEmpty) {
        relayChannel = RelayChannelGrant(channelId: cid, joinToken: token);
      }
    }

    final grantExpiresAt = _now().add(const Duration(seconds: 30));
    request.approved = true;

    final joiner = request.joiner;
    if (joiner != null && !joiner.isClosed) {
      joiner.send(<String, Object?>{
        _RendezvousField.type: _RendezvousMessageType.approved,
        _RendezvousField.requestId: requestId,
        _RendezvousField.sessionId: session.sessionId,
        _RendezvousField.displayName: request.displayName,
        _RendezvousField.joinSecret: encodeSecret(joinSecret),
        _RendezvousField.hostIdentityPublicKey: encodeSecret(
          session.hostIdentityPublicKey,
        ),
        _RendezvousField.grantExpiresAt: grantExpiresAt.toIso8601String(),
        _RendezvousField.directEndpoints: <Object?>[
          for (final ep in session.directEndpoints)
            <String, Object?>{
              _RendezvousField.host: ep.host,
              _RendezvousField.port: ep.port,
            },
        ],
        if (session.relay != null && relayChannel != null)
          _RendezvousField.relay: <String, Object?>{
            _RendezvousField.endpoint: <String, Object?>{
              _RendezvousField.host: session.relay!.host,
              _RendezvousField.port: session.relay!.port,
            },
            _RendezvousField.channelId: relayChannel.channelId,
            _RendezvousField.joinToken: relayChannel.joinToken,
          },
      });
    }

    _eventsAdd(
      RendezvousServiceJoinApprovedEvent(session.sessionId, requestId),
    );
    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.approved,
      _RendezvousField.requestId: requestId,
    });
  }

  void _handleHostReject(
    ControlConnection connection,
    _HostSession session,
    Map<String, Object?> message,
  ) {
    final requestId = _asString(message, _RendezvousField.requestId);
    final reason =
        _asString(message, _RendezvousField.reason) ??
        'The host declined your request to join.';

    if (requestId == null || requestId.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'requestId is required.',
      );
      return;
    }
    final request = session.getPendingRequest(requestId);
    if (request == null || request.resolved) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'No pending join request with id "$requestId".',
      );
      return;
    }
    request.withdrawn = true;

    final joiner = request.joiner;
    if (joiner != null && !joiner.isClosed) {
      joiner.send(<String, Object?>{
        _RendezvousField.type: _RendezvousMessageType.rejected,
        _RendezvousField.errorCode: NetworkErrorCode.joinRejected.name,
        _RendezvousField.message: reason,
      });
    }

    session.removePendingRequest(requestId);
    _eventsAdd(
      RendezvousServiceJoinRejectedEvent(session.sessionId, requestId, reason),
    );
    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.rejected,
      _RendezvousField.requestId: requestId,
    });
  }

  void _handleHostUpdatePresence(
    ControlConnection connection,
    _HostSession session,
    Map<String, Object?> message,
  ) {
    final currentPlayers = _asInt(message, _RendezvousField.currentPlayers);
    final closed = _asBool(message, _RendezvousField.closed);

    if (currentPlayers != null && currentPlayers >= 0) {
      session.currentPlayers = currentPlayers;
    }
    if (closed != null) {
      session.closed = closed;
    }

    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.registered, // ack
    });
  }

  void _closeHostSession(String sessionId, String reason) {
    final session = _sessions.remove(sessionId);
    if (session == null) return;
    _codeToSession.remove(session.invitationCodeHash);
    session.close();
    _eventsAdd(RendezvousServiceSessionClosedEvent(sessionId, reason));
  }

  // -----------------------------------------------------------------------
  // Joiner handling

  String? _handleResolve(
    ControlConnection connection,
    Map<String, Object?> message,
  ) {
    final invitationCode = _asString(message, 'invitationCode');
    final displayName = _asString(message, _RendezvousField.displayName);

    if (invitationCode == null || invitationCode.isEmpty) {
      _sendError(
        connection,
        NetworkErrorCode.invalidMessage,
        'invitationCode is required.',
      );
      return null;
    }
    if (displayName == null ||
        displayName.trim().isEmpty ||
        displayName.trim().length > 40) {
      _sendError(
        connection,
        NetworkErrorCode.invalidPlayerProfile,
        'Display name must be between 1 and 40 characters.',
      );
      return null;
    }

    final parsed = InvitationCode.tryParse(invitationCode);
    if (parsed == null) {
      _sendError(
        connection,
        NetworkErrorCode.invalidInvitationCode,
        'The invitation code is not valid.',
      );
      return null;
    }

    final codeHash = sha256Hex(utf8.encode(parsed.normalized));
    final sessionId = _codeToSession[codeHash];
    if (sessionId == null) {
      _sendError(
        connection,
        NetworkErrorCode.invalidInvitationCode,
        'The invitation code does not match any active game.',
      );
      return null;
    }

    final session = _sessions[sessionId];
    if (session == null) {
      _codeToSession.remove(codeHash);
      _sendError(
        connection,
        NetworkErrorCode.invalidInvitationCode,
        'The invitation code does not match any active game.',
      );
      return null;
    }
    if (session.isExpired) {
      _closeHostSession(sessionId, 'The invitation expired during lookup.');
      _sendError(
        connection,
        NetworkErrorCode.invitationExpired,
        'The invitation has expired.',
      );
      return null;
    }
    if (session.closed) {
      _sendError(
        connection,
        NetworkErrorCode.invitationClosed,
        'The lobby is closed.',
      );
      return null;
    }
    if (!session.isJoinable) {
      _sendError(connection, NetworkErrorCode.lobbyFull, 'The lobby is full.');
      return null;
    }

    final requestId = 'req-${DateTime.now().microsecondsSinceEpoch}';
    final request = session.addPendingRequest(
      requestId,
      displayName: displayName.trim(),
    );
    if (request == null) {
      _sendError(connection, NetworkErrorCode.lobbyFull, 'The lobby is full.');
      return null;
    }
    request.joiner = connection;

    connection.onClosed = (Object? error) {
      _connections.remove(connection);
      _withdrawJoinerRequest(sessionId, requestId);
    };

    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.stage,
      _RendezvousField.stage: 'contacting',
      _RendezvousField.message:
          'Resolved the invitation code. Waiting for the host.',
    });

    session._pendingRequests[requestId] = request;

    _eventsAdd(
      RendezvousServiceJoinRequestedEvent(
        sessionId,
        requestId,
        request.displayName,
      ),
    );

    // Notify the host of the new request.
    final hostConnection = _hostConnectionFor(sessionId);
    if (hostConnection != null && !hostConnection.isClosed) {
      hostConnection.send(<String, Object?>{
        _RendezvousField.type: _RendezvousMessageType.joinRequested,
        _RendezvousField.requestId: requestId,
        _RendezvousField.displayName: request.displayName,
        _RendezvousField.requestedAt: request.requestedAt.toIso8601String(),
        _RendezvousField.expiresAt: request.expiresAt.toIso8601String(),
      });
    }

    return sessionId;
  }

  void _handleJoinerMessage(
    ControlConnection connection,
    String sessionId,
    String type,
    Map<String, Object?> message,
  ) {
    switch (type) {
      case _RendezvousMessageType.cancel:
        final requestId = _asString(message, _RendezvousField.requestId);
        if (requestId != null && requestId.isNotEmpty) {
          _withdrawJoinerRequest(sessionId, requestId);
        }
        connection.send(<String, Object?>{
          _RendezvousField.type: _RendezvousMessageType.cancel,
          _RendezvousField.requestId: requestId,
        });
      default:
        _sendError(
          connection,
          NetworkErrorCode.invalidMessage,
          'Unknown joiner message type "$type".',
        );
    }
  }

  void _withdrawJoinerRequest(String? sessionId, String? requestId) {
    if (sessionId == null) return;
    final session = _sessions[sessionId];
    if (session == null) return;
    if (requestId != null) {
      final request = session.getPendingRequest(requestId);
      if (request != null && !request.resolved) {
        request.withdrawn = true;
        session.removePendingRequest(requestId);
        final joiner = request.joiner;
        if (joiner != null && !joiner.isClosed) {
          joiner.send(<String, Object?>{
            _RendezvousField.type: _RendezvousMessageType.rejected,
            _RendezvousField.errorCode: NetworkErrorCode.joinTimedOut.name,
            _RendezvousField.message: 'The join request was withdrawn.',
          });
        }
        _eventsAdd(
          RendezvousServiceJoinRejectedEvent(
            sessionId,
            requestId,
            'Withdrawn by joiner.',
          ),
        );
      }
    }
  }

  // -----------------------------------------------------------------------
  // Expiry and cleanup

  /// Expires any session whose TTL has passed and removes stale pending
  /// requests. Intended to be called periodically by the host session.
  void expireSessions() {
    final expired = <String>[];
    for (final entry in _sessions.entries) {
      final session = entry.value;
      if (session.isExpired) {
        expired.add(entry.key);
      } else {
        session.expireStaleRequests();
      }
    }
    for (final sessionId in expired) {
      _closeHostSession(sessionId, 'The invitation expired.');
    }
  }

  ControlConnection? _hostConnectionFor(String sessionId) =>
      _hostConnections[sessionId];

  void _sendError(
    ControlConnection connection,
    NetworkErrorCode code,
    String message,
  ) {
    connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.error,
      _RendezvousField.errorCode: code.name,
      _RendezvousField.message: message,
    });
  }

  void _eventsAdd(RendezvousServiceEvent event) {
    events?.add(event);
  }

  static String? _asString(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is String ? value : null;
  }

  static int? _asInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  static bool? _asBool(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is bool) return value;
    return null;
  }

  static List<Object?> _asList(Object? value, String key) {
    if (value is List) return value;
    return const <Object?>[];
  }
}

/// Observable events from a host's rendezvous control channel, translated
/// from the wire protocol into the typed [RendezvousHostEvent] contract.
class RendezvousHostChannelImpl implements RendezvousHostChannel {
  RendezvousHostChannelImpl(this._connection);

  final ControlConnection _connection;
  final StreamController<RendezvousHostEvent> _events =
      StreamController<RendezvousHostEvent>.broadcast();
  MultiplayerOperationResult? _registrationResult;
  Completer<MultiplayerOperationResult>? _pendingApprove;
  bool _closed = false;

  @override
  Stream<RendezvousHostEvent> get events => _events.stream;

  @override
  Future<MultiplayerOperationResult> register(
    HostRegistration registration,
  ) async {
    final codeHash = sha256Hex(
      utf8.encode(registration.invitationCode.normalized),
    );
    final completer = Completer<MultiplayerOperationResult>();

    _connection.onMessage = (Map<String, Object?> message) {
      final type = message[_RendezvousField.type];
      if (type is! String) return;
      switch (type) {
        case _RendezvousMessageType.registered:
          if (_registrationResult == null && !completer.isCompleted) {
            _registrationResult = const MultiplayerOperationResult.accepted(
              'Registered with the rendezvous service.',
            );
            completer.complete(_registrationResult!);
          }
        case _RendezvousMessageType.approved:
          final pendingApprove = _pendingApprove;
          if (pendingApprove != null && !pendingApprove.isCompleted) {
            _pendingApprove = null;
            pendingApprove.complete(
              const MultiplayerOperationResult.accepted(
                'Join request approved.',
              ),
            );
          }
        case _RendezvousMessageType.joinRequested:
          _events.add(_parseJoinRequested(message));
        case _RendezvousMessageType.joinWithdrawn:
          _events.add(_parseJoinWithdrawn(message));
        case _RendezvousMessageType.invitationExpired:
          _events.add(
            const RendezvousInvitationExpiredEvent(
              'The invitation expired at the rendezvous service.',
            ),
          );
        case _RendezvousMessageType.disconnected:
          _events.add(
            const RendezvousDisconnectedEvent(
              'The rendezvous service disconnected.',
            ),
          );
        case _RendezvousMessageType.error:
          _events.add(RendezvousErrorEvent(_parseNetworkError(message)));
          final pendingApprove = _pendingApprove;
          if (pendingApprove != null && !pendingApprove.isCompleted) {
            _pendingApprove = null;
            pendingApprove.complete(
              MultiplayerOperationResult.rejectedMessage(
                _parseNetworkError(message).code,
                _parseNetworkError(message).message,
              ),
            );
          }
        default:
          break;
      }
    };
    _connection.onClosed = (Object? error) {
      _closed = true;
      if (!completer.isCompleted) {
        completer.complete(
          MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.connectionLost,
            error != null
                ? 'The rendezvous connection closed: $error'
                : 'The rendezvous connection closed.',
          ),
        );
      }
      _events.add(
        RendezvousDisconnectedEvent(
          error != null
              ? 'The rendezvous connection closed: $error'
              : 'The rendezvous connection closed.',
        ),
      );
      _events.close();
    };

    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.register,
      _RendezvousField.sessionId: registration.sessionId,
      _RendezvousField.invitationCodeHash: codeHash,
      _RendezvousField.invitationTtlSec: registration.invitationTtl.inSeconds,
      _RendezvousField.maxPlayers: registration.maxPlayers,
      _RendezvousField.currentPlayers: registration.currentPlayers,
      _RendezvousField.hostIdentityPublicKey:
          registration.hostIdentityPublicKey,
      _RendezvousField.directEndpoints: <Object?>[
        for (final ep in registration.directEndpoints)
          <String, Object?>{
            _RendezvousField.host: ep.host,
            _RendezvousField.port: ep.port,
          },
      ],
      if (registration.relay != null)
        _RendezvousField.relay: <String, Object?>{
          _RendezvousField.host: registration.relay!.host,
          _RendezvousField.port: registration.relay!.port,
        },
    });

    try {
      return await completer.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.timeout,
          'The rendezvous service did not confirm registration.',
        ),
      );
    } on MultiplayerOperationResult {
      rethrow;
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Registration failed: $error',
      );
    }
  }

  RendezvousJoinRequestedEvent _parseJoinRequested(
    Map<String, Object?> message,
  ) {
    final requestId = _asStringOpt(message, _RendezvousField.requestId) ?? '';
    final displayName =
        _asStringOpt(message, _RendezvousField.displayName) ?? '';
    final requestedAt =
        _asIsoDateTime(message, _RendezvousField.requestedAt) ?? DateTime.now();
    final expiresAt =
        _asIsoDateTime(message, _RendezvousField.expiresAt) ??
        requestedAt.add(pendingRequestTtl);
    return RendezvousJoinRequestedEvent(
      PendingJoinRequest(
        requestId: requestId,
        displayName: displayName,
        requestedAt: requestedAt,
        expiresAt: expiresAt,
      ),
    );
  }

  RendezvousJoinWithdrawnEvent _parseJoinWithdrawn(
    Map<String, Object?> message,
  ) {
    final requestId = _asStringOpt(message, _RendezvousField.requestId) ?? '';
    final reason = _asStringOpt(message, _RendezvousField.reason);
    return RendezvousJoinWithdrawnEvent(requestId, reason: reason);
  }

  NetworkError _parseNetworkError(Map<String, Object?> message) {
    final codeName =
        _asStringOpt(message, _RendezvousField.errorCode) ??
        NetworkErrorCode.internalError.name;
    final code =
        NetworkErrorCode.values.where((c) => c.name == codeName).firstOrNull ??
        NetworkErrorCode.internalError;
    final messageText =
        _asStringOpt(message, _RendezvousField.message) ??
        'The rendezvous service reported an error.';
    return NetworkError(code, messageText);
  }

  @override
  Future<MultiplayerOperationResult> approve(
    String requestId,
    ApprovalGrant grant,
  ) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }
    final relayChannelJson = <String, Object?>{};
    if (grant.relayChannel != null) {
      relayChannelJson[_RendezvousField.channelId] =
          grant.relayChannel!.channelId;
      relayChannelJson[_RendezvousField.joinToken] =
          grant.relayChannel!.joinToken;
    }
    final completer = Completer<MultiplayerOperationResult>();
    _pendingApprove = completer;
    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.approve,
      _RendezvousField.requestId: requestId,
      _RendezvousField.grantId: grant.requestId,
      // The join secret travels on the wire as base64url of 32 random bytes;
      // the service validates that length and forwards it to the joiner.
      _RendezvousField.joinSecret: grant.joinSecret,
      _RendezvousField.relayChannel: relayChannelJson,
    });
    try {
      return await completer.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          _pendingApprove = null;
          return MultiplayerOperationResult.rejectedMessage(
            NetworkErrorCode.timeout,
            'The rendezvous service did not confirm the approval.',
          );
        },
      );
    } catch (error) {
      _pendingApprove = null;
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Approval failed: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> reject(
    String requestId, {
    String reason = 'The host declined your request to join.',
  }) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }
    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.reject,
      _RendezvousField.requestId: requestId,
      _RendezvousField.reason: reason,
    });
    return const MultiplayerOperationResult.accepted('Join request rejected.');
  }

  @override
  Future<MultiplayerOperationResult> updatePresence({
    required int currentPlayers,
    required int approvedOutstanding,
    required bool closed,
  }) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }
    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.updatePresence,
      _RendezvousField.currentPlayers: currentPlayers,
      _RendezvousField.approvedOutstanding: approvedOutstanding,
      _RendezvousField.closed: closed,
    });
    return const MultiplayerOperationResult.accepted('Presence updated.');
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _connection.send(<String, Object?>{
        _RendezvousField.type: _RendezvousMessageType.close,
      });
    } catch (_) {}
    await _connection.close();
    await _events.close();
  }

  static String? _asStringOpt(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is String ? value : null;
  }

  static DateTime? _asIsoDateTime(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! String) return null;
    try {
      return DateTime.parse(value);
    } catch (_) {
      return null;
    }
  }
}

/// Observable events from a joiner's rendezvous channel, translated from the
/// wire protocol into the typed [RendezvousJoinEvent] contract.
class RendezvousJoinChannelImpl implements RendezvousJoinChannel {
  RendezvousJoinChannelImpl(this._connection);

  final ControlConnection _connection;
  final StreamController<RendezvousJoinEvent> _events =
      StreamController<RendezvousJoinEvent>.broadcast();
  final Completer<RendezvousJoinDecision> _decision =
      Completer<RendezvousJoinDecision>();
  bool _closed = false;

  @override
  Stream<RendezvousJoinEvent> get events => _events.stream;

  @override
  Future<RendezvousJoinDecision> requestJoin({
    required String code,
    required String displayName,
  }) async {
    if (_closed) {
      return RendezvousJoinDecision.rejected(
        NetworkError(
          NetworkErrorCode.connectionLost,
          'The rendezvous channel is closed.',
        ),
      );
    }

    _connection.onMessage = (Map<String, Object?> message) {
      final type = message[_RendezvousField.type];
      if (type is! String) return;
      switch (type) {
        case _RendezvousMessageType.stage:
          if (!_decision.isCompleted) {
            final stageName =
                _asStringOpt(message, _RendezvousField.stage) ?? 'contacting';
            final messageText =
                _asStringOpt(message, _RendezvousField.message) ?? '';
            final stage = stageName == 'awaitingApproval'
                ? RendezvousJoinStage.awaitingApproval
                : RendezvousJoinStage.contacting;
            _events.add(
              RendezvousJoinStageEvent(stage: stage, message: messageText),
            );
          }
        case _RendezvousMessageType.approved:
          if (!_decision.isCompleted) {
            _completeApproved(message);
          }
        case _RendezvousMessageType.rejected:
          if (!_decision.isCompleted) {
            _completeRejected(message);
          }
        case _RendezvousMessageType.error:
          if (!_decision.isCompleted) {
            _completeRejectedError(message);
          }
        default:
          break;
      }
    };
    _connection.onClosed = (Object? error) {
      _closed = true;
      if (!_decision.isCompleted) {
        _decision.complete(
          RendezvousJoinDecision.rejected(
            NetworkError(
              NetworkErrorCode.connectionLost,
              error != null
                  ? 'The rendezvous connection closed: $error'
                  : 'The rendezvous connection closed.',
            ),
          ),
        );
      }
      _events.close();
    };

    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.resolve,
      'invitationCode': code,
      _RendezvousField.displayName: displayName,
    });

    return _decision.future;
  }

  void _completeApproved(Map<String, Object?> message) {
    final requestId = _asStringOpt(message, _RendezvousField.requestId) ?? '';
    final sessionId = _asStringOpt(message, _RendezvousField.sessionId) ?? '';
    final displayName =
        _asStringOpt(message, _RendezvousField.displayName) ?? '';
    final encodedJoinSecret = _asStringOpt(
      message,
      _RendezvousField.joinSecret,
    );
    final joinSecretBytes = encodedJoinSecret == null
        ? null
        : decodeSecret(encodedJoinSecret);
    if (encodedJoinSecret == null || joinSecretBytes == null) {
      _decision.complete(
        RendezvousJoinDecision.rejected(
          NetworkError(
            NetworkErrorCode.invalidMessage,
            'The join secret was missing or malformed.',
          ),
        ),
      );
      return;
    }
    final hostIdentityPublicKey = _asStringOpt(
      message,
      _RendezvousField.hostIdentityPublicKey,
    );
    final fingerprint = _asStringOpt(
      message,
      _RendezvousField.hostIdentityFingerprint,
    );
    final grantExpiresAt = _asIsoDateTimeOpt(
      message,
      _RendezvousField.grantExpiresAt,
    );

    final directEndpoints = <DirectEndpoint>[];
    final endpointsJson = message[_RendezvousField.directEndpoints];
    if (endpointsJson is List) {
      for (final entry in endpointsJson) {
        if (entry is! Map) continue;
        final host = entry[_RendezvousField.host];
        final port = entry[_RendezvousField.port];
        if (host is String &&
            host.isNotEmpty &&
            port is int &&
            port >= 1 &&
            port <= 65535) {
          directEndpoints.add(DirectEndpoint(host, port));
        }
      }
    }

    RelayEndpointInfo? relay;
    final relayJson = message[_RendezvousField.relay];
    if (relayJson is Map<String, Object?>) {
      final endpointJson = relayJson[_RendezvousField.endpoint];
      final channelId = relayJson[_RendezvousField.channelId];
      final joinToken = relayJson[_RendezvousField.joinToken];
      if (endpointJson is Map<String, Object?> &&
          channelId is String &&
          channelId.isNotEmpty &&
          joinToken is String &&
          joinToken.isNotEmpty) {
        final epHost = endpointJson[_RendezvousField.host];
        final epPort = endpointJson[_RendezvousField.port];
        if (epHost is String &&
            epHost.isNotEmpty &&
            epPort is int &&
            epPort >= 1 &&
            epPort <= 65535) {
          relay = RelayEndpointInfo(
            endpoint: ServiceEndpoint(epHost, epPort),
            channelId: channelId,
            joinToken: joinToken,
          );
        }
      }
    }

    final decision = RendezvousJoinDecision.approved(
      requestId: requestId,
      sessionId: sessionId,
      displayName: displayName,
      joinSecret: encodedJoinSecret,
      hostIdentityPublicKey: hostIdentityPublicKey,
      hostIdentityFingerprint: fingerprint,
      directEndpoints: directEndpoints,
      relay: relay,
      grantExpiresAt: grantExpiresAt,
    );
    _decision.complete(decision);
  }

  void _completeRejected(Map<String, Object?> message) {
    final codeName =
        _asStringOpt(message, _RendezvousField.errorCode) ??
        NetworkErrorCode.joinRejected.name;
    final code =
        NetworkErrorCode.values.where((c) => c.name == codeName).firstOrNull ??
        NetworkErrorCode.joinRejected;
    final messageText =
        _asStringOpt(message, _RendezvousField.message) ??
        'The join request was rejected.';
    _decision.complete(
      RendezvousJoinDecision.rejected(NetworkError(code, messageText)),
    );
  }

  void _completeRejectedError(Map<String, Object?> message) {
    final codeName =
        _asStringOpt(message, _RendezvousField.errorCode) ??
        NetworkErrorCode.internalError.name;
    final code =
        NetworkErrorCode.values.where((c) => c.name == codeName).firstOrNull ??
        NetworkErrorCode.internalError;
    final messageText =
        _asStringOpt(message, _RendezvousField.message) ??
        'The rendezvous service reported an error.';
    _decision.complete(
      RendezvousJoinDecision.rejected(NetworkError(code, messageText)),
    );
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    _connection.send(<String, Object?>{
      _RendezvousField.type: _RendezvousMessageType.cancel,
      _RendezvousField.requestId: 'cancel',
    });
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _connection.close();
    await _events.close();
  }

  static String? _asStringOpt(Map<String, Object?> map, String key) {
    final value = map[key];
    return value is String ? value : null;
  }

  static DateTime? _asIsoDateTimeOpt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! String) return null;
    try {
      return DateTime.parse(value);
    } catch (_) {
      return null;
    }
  }
}

/// A factory that creates rendezvous channels connected to a local development
/// service running on loopback.
class LocalRendezvousClientFactory implements RendezvousClientFactory {
  LocalRendezvousClientFactory(this.endpoint);

  final ServiceEndpoint endpoint;

  @override
  RendezvousHostChannel createHostChannel(ServiceEndpoint endpoint) {
    return _connectHost(endpoint);
  }

  @override
  RendezvousJoinChannel createJoinChannel(ServiceEndpoint endpoint) {
    return _connectJoin(endpoint);
  }

  RendezvousHostChannel _connectHost(ServiceEndpoint endpoint) {
    return _HostChannelSocket(endpoint);
  }

  RendezvousJoinChannel _connectJoin(ServiceEndpoint endpoint) {
    return _JoinChannelSocket(endpoint);
  }
}

/// Socket-backed host channel that connects to the rendezvous service.
class _HostChannelSocket implements RendezvousHostChannel {
  _HostChannelSocket(this._endpoint);

  final ServiceEndpoint _endpoint;
  ControlConnection? _connection;
  RendezvousHostChannelImpl? _channel;

  @override
  Stream<RendezvousHostEvent> get events =>
      _channel?.events ?? const Stream<RendezvousHostEvent>.empty();

  @override
  Future<MultiplayerOperationResult> register(
    HostRegistration registration,
  ) async {
    final socket = await Socket.connect(
      _endpoint.host,
      _endpoint.port,
      timeout: const Duration(seconds: 10),
    );
    _connection = ControlConnection.attach(socket);
    _channel = RendezvousHostChannelImpl(_connection!);
    return _channel!.register(registration);
  }

  @override
  Future<MultiplayerOperationResult> approve(
    String requestId,
    ApprovalGrant grant,
  ) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.approve(requestId, grant);
  }

  @override
  Future<MultiplayerOperationResult> reject(
    String requestId, {
    String reason = 'The host declined your request to join.',
  }) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.reject(requestId, reason: reason);
  }

  @override
  Future<MultiplayerOperationResult> updatePresence({
    required int currentPlayers,
    required int approvedOutstanding,
    required bool closed,
  }) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.updatePresence(
      currentPlayers: currentPlayers,
      approvedOutstanding: approvedOutstanding,
      closed: closed,
    );
  }

  @override
  Future<void> close() async {
    await _connection?.close();
    _connection = null;
    _channel = null;
  }
}

/// Socket-backed join channel that connects to the rendezvous service.
class _JoinChannelSocket implements RendezvousJoinChannel {
  _JoinChannelSocket(this._endpoint);

  final ServiceEndpoint _endpoint;
  ControlConnection? _connection;
  RendezvousJoinChannelImpl? _channel;

  @override
  Stream<RendezvousJoinEvent> get events =>
      _channel?.events ?? const Stream<RendezvousJoinEvent>.empty();

  @override
  Future<RendezvousJoinDecision> requestJoin({
    required String code,
    required String displayName,
  }) async {
    final socket = await Socket.connect(
      _endpoint.host,
      _endpoint.port,
      timeout: const Duration(seconds: 10),
    );
    _connection = ControlConnection.attach(socket);
    _channel = RendezvousJoinChannelImpl(_connection!);
    return _channel!.requestJoin(code: code, displayName: displayName);
  }

  @override
  Future<void> cancel() async {
    final channel = _channel;
    if (channel == null) return;
    await channel.cancel();
  }

  @override
  Future<void> close() async {
    await _connection?.close();
    _connection = null;
    _channel = null;
  }
}
