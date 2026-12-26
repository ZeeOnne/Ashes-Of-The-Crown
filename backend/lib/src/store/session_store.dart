library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/session.dart';
import '../errors.dart';

/// Abstraction over session persistence.
///
/// The local development implementation ([InMemorySessionStore]) runs without
/// AWS credentials and is used by tests. The [DynamoDbSessionStore] is the
/// AWS-backed implementation and is the only code that depends on the AWS
/// client library. Server-side AWS credentials are used only by that adapter.
abstract class SessionStore {
  /// Clock used for expiry and rate-limit windows. Defaults to [DateTime.now].
  DateTime Function() get now;

  /// Number of sessions currently registered.
  int get sessionCount;

  /// Registers a host session keyed by the hashed invitation code.
  Future<SignalingOperationResult<SessionReceipt>> registerSession(
    SessionRegistration registration,
  );

  /// Resolves an active session by hashed invitation code.
  ///
  /// Returns `null` when the code is unknown, the session expired, or the
  /// session is closed/full.
  Future<SessionRecord?> resolveSession(String codeHash);

  /// Stages a single-use join grant so it can be claimed by [claimGrant].
  Future<SignalingOperationResult<void>> stageGrant(JoinGrant grant);

  /// Atomically claims a single-use join grant [grantId] exactly once.
  Future<JoinGrant?> claimGrant(String grantId, DateTime now);

  /// Records a failed authorisation attempt for [grantId] (rate limiting).
  Future<void> recordGrantFailure(String grantId);

  /// Creates a pending join request for [sessionId]. Returns `null` when the
  /// session cannot accept joins (unknown, expired, closed or full).
  Future<JoinRequest?> createJoinRequest(String sessionId, String displayName);

  /// Lists pending join requests for [sessionId] (host-side polling).
  Future<List<JoinRequest>> listJoinRequests(String sessionId);

  /// Returns a join request by id regardless of status, or `null` when the
  /// request id is unknown.
  Future<JoinRequest?> getJoinRequest(String requestId);

  /// Approves [requestId], staging [joinSecret] as a single-use grant for the
  /// waiting joiner.
  Future<SignalingOperationResult<JoinGrant>> approveJoinRequest(
    String requestId, {
    required String joinSecret,
    String? relayChannelId,
    String? relayJoinToken,
  });

  /// Rejects [requestId]. Returns `true` when a pending request was found.
  Future<bool> rejectJoinRequest(String requestId, {String? reason});

  /// Returns the staged grant for an approved [requestId] (joiner-side
  /// decision polling), or `null` when not yet approved.
  Future<JoinGrant?> getApprovedGrant(String requestId);

  /// Refreshes the session expiry (host heartbeat). Returns `false` when the
  /// session is unknown, closed, or already expired.
  Future<bool> heartbeat(String sessionId, {required Duration ttl});

  /// Host-controlled session closure. Returns `false` when the session is
  /// unknown.
  Future<bool> closeSession(String sessionId, {String? reason});

  /// Expires every session whose TTL has passed and returns their session ids.
  Future<List<String>> expireSessions();

  /// Records a failed invitation-code lookup for [identifier] (an IP or code
  /// hash). Returns `true` when the identifier is now rate limited.
  Future<bool> recordFailedLookup(String identifier);

  /// Whether [identifier] is currently rate limited.
  Future<bool> isRateLimited(String identifier);

  /// Observability events: registrations, expirations, closures and grant
  /// claims.
  Stream<SessionStoreEvent> get events;

  /// Releases connections and timers held by the store.
  Future<void> dispose();
}

sealed class SessionStoreEvent {
  const SessionStoreEvent();
}

final class SessionStoreRegisteredEvent extends SessionStoreEvent {
  const SessionStoreRegisteredEvent(this.sessionId, this.codeHash);
  final String sessionId;
  final String codeHash;
}

final class SessionStoreSessionClosedEvent extends SessionStoreEvent {
  const SessionStoreSessionClosedEvent(this.sessionId, this.reason);
  final String sessionId;
  final String reason;
}

final class SessionStoreGrantClaimedEvent extends SessionStoreEvent {
  const SessionStoreGrantClaimedEvent(this.sessionId, this.grantId);
  final String sessionId;
  final String grantId;
}

/// Default invitation TTL for a private session.
const Duration defaultInvitationTtl = Duration(minutes: 15);

/// Longest invitation TTL a host may request.
const Duration maxInvitationTtl = Duration(hours: 1);

/// Default grant lifetime: an approved grant waits this long for the joiner.
const Duration defaultGrantTtl = Duration(seconds: 30);

/// Maximum failed invitation-code lookups per identifier before rate limiting.
const int maxFailedLookupsPerIdentifier = 5;

/// Window over which failed lookup attempts are counted.
const Duration lookupRateWindow = Duration(minutes: 1);

/// SHA-256 hash of a normalized invitation code, suitable for storage.
String hashInvitationCode(String code) {
  final bytes = utf8.encode(code);
  return sha256.convert(bytes).toString();
}
