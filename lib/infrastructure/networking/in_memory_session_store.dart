import 'dart:async';

import '../../game_engine/multiplayer/online_models.dart';
import 'secure_channel.dart';
import 'session_store.dart';

class InMemorySessionStore implements SessionStore {
  InMemorySessionStore({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, _StoredSession> _sessions = {};
  final Map<String, String> _codeToSession = {};
  final Map<String, _StoredGrant> _grants = {};
  final Set<String> _claimedGrants = {};
  final Map<String, List<DateTime>> _failedLookups = {};
  final StreamController<SessionStoreEvent> _events =
      StreamController<SessionStoreEvent>.broadcast();

  @override
  DateTime Function() get now => _now;

  @override
  int get sessionCount => _sessions.length;

  @override
  Stream<SessionStoreEvent> get events => _events.stream;

  @override
  Future<SessionOperationResult<SessionReceipt>> registerSession(
    SessionRegistration registration,
  ) async {
    // Validation.
    if (registration.sessionId.isEmpty) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'sessionId is required.',
        ),
      );
    }
    if (registration.invitationTtl < minInvitationTtl ||
        registration.invitationTtl > maxInvitationTtl) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'invitationTtl out of range.',
        ),
      );
    }
    if (registration.maxPlayers < 2 || registration.maxPlayers > 8) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'maxPlayers must be between 2 and 8.',
        ),
      );
    }
    if (registration.currentPlayers < 1 ||
        registration.currentPlayers > registration.maxPlayers) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'currentPlayers out of range.',
        ),
      );
    }
    if (registration.hostIdentityPublicKey.length != 32) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'hostIdentityPublicKey must be 32 bytes.',
        ),
      );
    }
    if (registration.directEndpoints.isEmpty) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.invalidRegistration,
          'directEndpoints required.',
        ),
      );
    }
    final codeHash = hashInvitationCode(registration.invitationCode);
    if (_sessions.containsKey(registration.sessionId) ||
        _codeToSession.containsKey(codeHash)) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.sessionAlreadyExists,
          'Session already exists.',
        ),
      );
    }

    final expiresAt = _now().add(registration.invitationTtl);
    final stored = _StoredSession(
      sessionId: registration.sessionId,
      codeHash: codeHash,
      expiresAt: expiresAt,
      maxPlayers: registration.maxPlayers,
      currentPlayers: registration.currentPlayers,
      hostIdentityPublicKey: List<int>.from(registration.hostIdentityPublicKey),
      directEndpoints: List<DirectEndpoint>.from(registration.directEndpoints),
      relay: registration.relay,
      closed: false,
    );
    _sessions[registration.sessionId] = stored;
    _codeToSession[codeHash] = registration.sessionId;
    _events.add(SessionStoreRegisteredEvent(registration.sessionId, codeHash));
    return SessionOperationResult.accepted(
      SessionReceipt(sessionId: registration.sessionId, expiresAt: expiresAt),
    );
  }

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
  Future<SessionOperationResult<void>> stageGrant(JoinGrant grant) async {
    final session = _sessions[grant.sessionId ?? ''];
    if (session == null) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.sessionNotFound,
          'Session not found.',
        ),
      );
    }
    if (_claimedGrants.contains(grant.grantId)) {
      return SessionOperationResult.rejected(
        const SessionStoreError(
          SessionStoreErrorCode.grantAlreadyClaimed,
          'Grant already claimed.',
        ),
      );
    }
    _grants[grant.grantId] = _StoredGrant(grant);
    return const SessionOperationResult.accepted(null);
  }

  @override
  Future<JoinGrant?> claimGrant(String grantId, DateTime now) async {
    final stored = _grants[grantId];
    if (stored == null) return null;
    if (_claimedGrants.contains(grantId)) return null;
    if (stored.grant.expiresAt.isBefore(now) ||
        stored.grant.expiresAt.isAtSameMomentAs(now)) {
      // expired: now >= expiresAt
      if (!now.isBefore(stored.grant.expiresAt)) return null;
    }
    if (!now.isBefore(stored.grant.expiresAt)) return null;
    _claimedGrants.add(grantId);
    _events.add(SessionStoreGrantClaimedEvent('', grantId));
    return stored.grant;
  }

  @override
  Future<void> recordGrantFailure(String grantId) async {
    // No-op persistence; rate limiting tracked separately.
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
  final int currentPlayers;
  final List<int> hostIdentityPublicKey;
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
