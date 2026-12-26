library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'session_store.dart';
import '../models/session.dart';
import '../errors.dart';

/// In-memory session store for local development and automated testing.
///
/// Runs without AWS credentials, AWS account, or network access. Concurrency
/// on a single Dart isolate is serialized by the event loop, so check-then-act
/// sequences are atomic with respect to other operations on this store.
class InMemorySessionStore implements SessionStore {
  InMemorySessionStore({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, _StoredSession> _sessions = {};
  final Map<String, String> _codeToSession = {};
  final Map<String, _StoredGrant> _grants = {};
  final Set<String> _claimedGrants = {};
  final Map<String, List<DateTime>> _failedLookups = {};
  final Map<String, JoinRequest> _joinRequests = {};
  final Map<String, List<String>> _sessionRequests = {};
  final Map<String, JoinGrant> _grantsByRequest = {};
  final Random _random = Random.secure();
  final StreamController<SessionStoreEvent> _events =
      StreamController<SessionStoreEvent>.broadcast();

  @override
  DateTime Function() get now => _now;

  @override
  int get sessionCount => _sessions.length;

  @override
  Stream<SessionStoreEvent> get events => _events.stream;

  @override
  Future<SignalingOperationResult<SessionReceipt>> registerSession(
    SessionRegistration registration,
  ) async {
    if (registration.sessionId.isEmpty) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'sessionId is required.',
      );
    }
    if (registration.invitationTtlSec <= 0) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'invitationTtlSec must be positive.',
      );
    }
    final ttl = Duration(seconds: registration.invitationTtlSec);
    if (ttl < const Duration(seconds: 1) || ttl > maxInvitationTtl) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'invitationTtlSec out of range.',
      );
    }
    if (registration.maxPlayers < 2 || registration.maxPlayers > 8) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'maxPlayers must be between 2 and 8.',
      );
    }
    if (registration.currentPlayers < 1 ||
        registration.currentPlayers > registration.maxPlayers) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'currentPlayers out of range.',
      );
    }
    try {
      base64Url.decode(registration.hostIdentityPublicKey);
    } catch (_) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'hostIdentityPublicKey must be valid base64url.',
      );
    }
    final keyBytes = base64Url.decode(registration.hostIdentityPublicKey);
    if (keyBytes.length != 32) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'hostIdentityPublicKey must be 32 bytes.',
      );
    }
    if (registration.directEndpoints.isEmpty) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'directEndpoints required.',
      );
    }

    final codeHash = hashInvitationCode(registration.invitationCode);
    if (_sessions.containsKey(registration.sessionId) ||
        _codeToSession.containsKey(codeHash)) {
      return _reject(
        SignalingErrorCode.sessionAlreadyExists,
        'Session already exists.',
      );
    }

    final expiresAt = _now().add(ttl);
    final stored = _StoredSession(
      sessionId: registration.sessionId,
      codeHash: codeHash,
      expiresAt: expiresAt,
      maxPlayers: registration.maxPlayers,
      currentPlayers: registration.currentPlayers,
      hostIdentityPublicKey: registration.hostIdentityPublicKey,
      directEndpoints: List<DirectEndpoint>.from(registration.directEndpoints),
      relay: registration.relay,
      closed: false,
    );
    _sessions[registration.sessionId] = stored;
    _codeToSession[codeHash] = registration.sessionId;
    _events.add(SessionStoreRegisteredEvent(registration.sessionId, codeHash));
    return SignalingOperationResult.accepted(
      SessionReceipt(sessionId: registration.sessionId, expiresAt: expiresAt),
    );
  }

  SignalingOperationResult<T> _reject<T>(
    SignalingErrorCode code,
    String message,
  ) => SignalingOperationResult.rejected(SignalingError(code, message));

  @override
  Future<SessionRecord?> resolveSession(String codeHash) async {
    final sessionId = _codeToSession[codeHash];
    if (sessionId == null) return null;
    final session = _sessions[sessionId];
    if (session == null) {
      _codeToSession.remove(codeHash);
      return null;
    }
    if (session.isExpiredAt(_now())) {
      await _expireSession(sessionId);
      return null;
    }
    if (session.closed) return null;
    if (session.currentPlayers >= session.maxPlayers) return null;
    return session.toRecord();
  }

  @override
  Future<SignalingOperationResult<void>> stageGrant(JoinGrant grant) async {
    final session = _sessions[grant.sessionId];
    if (session == null) {
      return _reject(SignalingErrorCode.sessionNotFound, 'Session not found.');
    }
    if (_claimedGrants.contains(grant.grantId)) {
      return _reject(
        SignalingErrorCode.grantAlreadyClaimed,
        'Grant already claimed.',
      );
    }
    _grants[grant.grantId] = _StoredGrant(grant);
    return const SignalingOperationResult.accepted(null);
  }

  @override
  Future<JoinGrant?> claimGrant(String grantId, DateTime now) async {
    final stored = _grants[grantId];
    if (stored == null) return null;
    if (_claimedGrants.contains(grantId)) return null;
    if (!now.isBefore(stored.grant.expiresAt)) return null;
    _claimedGrants.add(grantId);
    _events.add(SessionStoreGrantClaimedEvent(stored.grant.sessionId, grantId));
    return stored.grant;
  }

  @override
  Future<void> recordGrantFailure(String grantId) async {
    // No-op persistence; rate limiting tracked separately.
  }

  @override
  Future<JoinRequest?> createJoinRequest(
    String sessionId,
    String displayName,
  ) async {
    final session = _sessions[sessionId];
    if (session == null) return null;
    final now = _now();
    if (session.closed) return null;
    if (session.isExpiredAt(now)) {
      await _expireSession(sessionId);
      return null;
    }
    if (session.currentPlayers >= session.maxPlayers) return null;
    final requestId = 'req-${_random.nextInt(0x7fffffff)}';
    final request = JoinRequest(
      requestId: requestId,
      sessionId: sessionId,
      displayName: displayName,
      requestedAt: now,
      expiresAt: now.add(const Duration(minutes: 2)),
    );
    _joinRequests[requestId] = request;
    _sessionRequests.putIfAbsent(sessionId, () => <String>[]).add(requestId);
    return request;
  }

  @override
  Future<List<JoinRequest>> listJoinRequests(String sessionId) async {
    final ids = _sessionRequests[sessionId];
    if (ids == null) return <JoinRequest>[];
    final now = _now();
    return ids
        .where((id) {
          final request = _joinRequests[id];
          if (request == null) return false;
          return request.status == 'pending' && now.isBefore(request.expiresAt);
        })
        .map((id) => _joinRequests[id]!)
        .toList();
  }

  @override
  Future<JoinRequest?> getJoinRequest(String requestId) async {
    final request = _joinRequests[requestId];
    if (request == null) return null;
    if (request.status == 'pending' && !_now().isBefore(request.expiresAt)) {
      return null;
    }
    return request;
  }

  @override
  Future<SignalingOperationResult<JoinGrant>> approveJoinRequest(
    String requestId, {
    required String joinSecret,
    String? relayChannelId,
    String? relayJoinToken,
  }) async {
    final request = _joinRequests[requestId];
    if (request == null || request.status != 'pending') {
      return SignalingOperationResult.rejected(
        const SignalingError(
          SignalingErrorCode.sessionNotFound,
          'No pending join request.',
        ),
      );
    }
    final now = _now();
    if (!now.isBefore(request.expiresAt)) {
      return SignalingOperationResult.rejected(
        const SignalingError(
          SignalingErrorCode.invitationExpired,
          'The join request has expired.',
        ),
      );
    }
    final grantId = 'grant-${_random.nextInt(0x7fffffff)}';
    final grant = JoinGrant(
      grantId: grantId,
      sessionId: request.sessionId,
      joinSecret: joinSecret,
      expiresAt: now.add(defaultGrantTtl),
      relayChannelId: relayChannelId,
      relayJoinToken: relayJoinToken,
    );
    _grants[grantId] = _StoredGrant(grant);
    _claimedGrants.add(grantId); // single-use: claimed at approval
    _grantsByRequest[requestId] = grant;
    request.status = 'approved';
    _events.add(SessionStoreGrantClaimedEvent(request.sessionId, grantId));
    return SignalingOperationResult.accepted(grant);
  }

  @override
  Future<bool> rejectJoinRequest(String requestId, {String? reason}) async {
    final request = _joinRequests[requestId];
    if (request == null || request.status != 'pending') return false;
    request.status = 'rejected';
    request.rejectionReason = reason;
    return true;
  }

  @override
  Future<JoinGrant?> getApprovedGrant(String requestId) async {
    final request = _joinRequests[requestId];
    if (request == null || request.status != 'approved') return null;
    return _grantsByRequest[requestId];
  }

  @override
  Future<bool> heartbeat(String sessionId, {required Duration ttl}) async {
    final session = _sessions[sessionId];
    if (session == null) return false;
    if (session.closed) return false;
    if (session.isExpiredAt(_now())) return false;
    session.expiresAt = _now().add(ttl);
    return true;
  }

  @override
  Future<bool> closeSession(String sessionId, {String? reason}) async {
    final session = _sessions.remove(sessionId);
    if (session == null) return false;
    _codeToSession.remove(session.codeHash);
    session.closed = true;
    _events.add(SessionStoreSessionClosedEvent(sessionId, reason ?? 'closed'));
    return true;
  }

  @override
  Future<List<String>> expireSessions() async {
    final expired = <String>[];
    for (final entry in _sessions.entries.toList()) {
      if (entry.value.isExpiredAt(_now())) {
        expired.add(entry.key);
      }
    }
    for (final id in expired) {
      await _expireSession(id);
    }
    return expired;
  }

  Future<void> _expireSession(String sessionId) async {
    final session = _sessions.remove(sessionId);
    if (session == null) return;
    _codeToSession.remove(session.codeHash);
    session.closed = true;
    _events.add(SessionStoreSessionClosedEvent(sessionId, 'expired'));
  }

  @override
  Future<bool> recordFailedLookup(String identifier) async {
    final now = _now();
    final list = _failedLookups.putIfAbsent(identifier, () => []);
    list.removeWhere((t) => !t.isAfter(now.subtract(lookupRateWindow)));
    list.add(now);
    return list.length >= maxFailedLookupsPerIdentifier;
  }

  @override
  Future<bool> isRateLimited(String identifier) async {
    final now = _now();
    final list = _failedLookups[identifier];
    if (list == null) return false;
    list.removeWhere((t) => !t.isAfter(now.subtract(lookupRateWindow)));
    return list.length >= maxFailedLookupsPerIdentifier;
  }

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

class _StoredSession {
  _StoredSession({
    required this.sessionId,
    required this.codeHash,
    required this.expiresAt,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
    required this.closed,
  });

  final String sessionId;
  final String codeHash;
  DateTime expiresAt;
  final int maxPlayers;
  int currentPlayers;
  final String hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;
  final ServiceEndpoint? relay;
  bool closed;

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  SessionRecord toRecord() => SessionRecord(
    sessionId: sessionId,
    codeHash: codeHash,
    expiresAt: expiresAt,
    maxPlayers: maxPlayers,
    currentPlayers: currentPlayers,
    hostIdentityPublicKey: hostIdentityPublicKey,
    directEndpoints: directEndpoints,
    relay: relay,
    closed: closed,
  );
}

class _StoredGrant {
  _StoredGrant(this.grant);
  final JoinGrant grant;
}
