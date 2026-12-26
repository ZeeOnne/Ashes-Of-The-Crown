/// Session coordination store for player-hosted Internet multiplayer.
///
/// The host's Windows PC remains the authoritative game host. The session store
/// is only responsible for session discovery and coordination: it never
/// receives lobby or game state, player commands, resources, or settlements.
///
/// Invitations codes are stored as SHA-256 hashes; the store never persists
/// plaintext codes. Grants are single-use and are claimed atomically (compare-
/// and-set) so concurrent clients and multiple host instances cannot both claim
/// the same invitation.
///
/// Implementations are injected through this interface. The local development
/// implementation ([InMemorySessionStore]) runs without AWS credentials and is
/// used by tests. The [DynamoDbSessionStore] is the AWS-backed implementation
/// and is the only code that depends on the AWS client library.
library;

import 'dart:async';
import 'dart:convert';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/secure_channel.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';

/// Machine-readable reasons a session-store operation can fail.
enum SessionStoreErrorCode {
  invalidRegistration,
  sessionNotFound,
  sessionExpired,
  sessionClosed,
  sessionAlreadyExists,
  lobbyFull,
  grantNotFound,
  grantExpired,
  grantAlreadyClaimed,
  rateLimited,
  internalError,
}

/// Structured error for session-store operations.
class SessionStoreError implements Exception {
  const SessionStoreError(this.code, this.message);

  final SessionStoreErrorCode code;
  final String message;

  @override
  String toString() => 'SessionStoreError(${code.name}): $message';
}

/// Outcome of a session-store operation carrying a typed value.
class SessionOperationResult<T> {
  const SessionOperationResult.accepted(this.value, [String message = ''])
    : accepted = true,
      _message = message,
      error = null;

  const SessionOperationResult.rejected(SessionStoreError this.error)
    : accepted = false,
      value = null,
      _message = '';

  final bool accepted;
  final T? value;
  final String _message;
  final SessionStoreError? error;

  /// Human-readable outcome; rejected results fall back to the error message.
  String get message => _message.isNotEmpty ? _message : (error?.message ?? '');
}

/// Input for [SessionStore.registerSession].
class SessionRegistration {
  const SessionRegistration({
    required this.sessionId,
    required this.invitationCode,
    required this.invitationTtl,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
  });

  /// Unique session identifier chosen by the host.
  final String sessionId;

  /// Plaintext invitation code (hashed before storage; never persisted).
  final InvitationCode invitationCode;

  /// Lifetime of the invitation.
  final Duration invitationTtl;

  /// Maximum players (2-8).
  final int maxPlayers;

  /// Current players, including the host.
  final int currentPlayers;

  /// Raw 32-byte Ed25519 host identity public key.
  final List<int> hostIdentityPublicKey;

  /// Direct TCP endpoints advertised to approved joiners.
  final List<DirectEndpoint> directEndpoints;

  /// Optional public relay endpoint used as a fallback.
  final ServiceEndpoint? relay;
}

/// Receipt returned after a successful registration.
class SessionReceipt {
  const SessionReceipt({required this.sessionId, required this.expiresAt});

  final String sessionId;
  final DateTime expiresAt;
}

/// One registered session visible to discovery lookups.
class SessionRecord {
  const SessionRecord({
    required this.sessionId,
    required this.codeHash,
    required this.expiresAt,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
    this.closed = false,
  });

  final String sessionId;
  final String codeHash;
  final DateTime expiresAt;
  final int maxPlayers;
  final int currentPlayers;
  final List<int> hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;
  final ServiceEndpoint? relay;
  final bool closed;

  /// Whether the invitation has expired at [now] (exclusive boundary).
  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  /// Whether the session can accept new joins at [now].
  bool isJoinableAt(DateTime now) =>
      !closed && !isExpiredAt(now) && currentPlayers < maxPlayers;
}

/// SHA-256 hash of a normalized invitation code, suitable for storage.
String hashInvitationCode(InvitationCode code) =>
    sha256Hex(utf8.encode(code.normalized));

/// Abstraction over session storage. Implementations decide where sessions live
/// (local memory for development, DynamoDB for production AWS).
///
/// All time-sensitive operations use the store's clock ([now]), which defaults
/// to [DateTime.now] and may be injected for deterministic tests.
abstract class SessionStore {
  /// Clock used for expiry and rate-limit windows. Defaults to [DateTime.now].
  DateTime Function() get now;

  /// Number of sessions currently registered.
  int get sessionCount;

  /// Registers a host session keyed by the hashed invitation code.
  ///
  /// Fails with [SessionStoreErrorCode.sessionAlreadyExists] when a session
  /// with the same session id or code hash is already active. Fails with
  /// [SessionStoreErrorCode.invalidRegistration] when the registration fails
  /// validation (bad TTL, capacity, endpoints, or identity key).
  Future<SessionOperationResult<SessionReceipt>> registerSession(
    SessionRegistration registration,
  );

  /// Resolves an active session by hashed invitation code.
  ///
  /// Returns `null` when the code is unknown, the session expired, or the
  /// session is closed/full. Never returns plaintext invitation codes.
  Future<SessionRecord?> resolveSession(String codeHash);

  /// Stages a single-use join grant so it can be claimed by [claimGrant].
  ///
  /// Fails with [SessionStoreErrorCode.sessionNotFound] when the grant's
  /// session is unknown. Re-staging the same grant id replaces it unless it
  /// has already been claimed.
  Future<SessionOperationResult<void>> stageGrant(JoinGrant grant);

  /// Atomically claims a single-use join grant [grantId] exactly once.
  ///
  /// Returns the [JoinGrant] when it exists, has not expired at [now], and has
  /// not been claimed before; otherwise returns `null`. A successful claim is
  /// permanent and is visible across instances (DynamoDB conditional write).
  /// Failed claims still record a failed-authorisation attempt.
  Future<JoinGrant?> claimGrant(String grantId, DateTime now);

  /// Records a failed authorisation attempt for [grantId] (rate limiting).
  Future<void> recordGrantFailure(String grantId);

  /// Refreshes the session expiry (host heartbeat). Returns `false` when the
  /// session is unknown, closed, or already expired.
  Future<bool> heartbeat(String sessionId, {required Duration ttl});

  /// Host-controlled session closure. Returns `false` when the session is
  /// unknown. Pending joiners are notified through the store's event stream.
  Future<bool> closeSession(String sessionId, {String? reason});

  /// Expires every session whose TTL has passed and returns their session ids.
  /// Intended to be called periodically (or via DynamoDB TTL).
  Future<List<String>> expireSessions();

  /// Records a failed invitation-code lookup for [identifier] (an IP or code
  /// hash). Returns `true` when the identifier is now rate limited.
  Future<bool> recordFailedLookup(String identifier);

  /// Whether [identifier] is currently rate limited.
  Future<bool> isRateLimited(String identifier);

  /// Observability events: registrations, expirations, closures and grant
  /// claims. Optional; implementations may provide an empty stream.
  Stream<SessionStoreEvent> get events;

  /// Releases connections and timers held by the store.
  Future<void> dispose();
}

/// Events emitted by a session store for observability and tests.
sealed class SessionStoreEvent {
  const SessionStoreEvent();
}

/// A host session was registered.
final class SessionStoreRegisteredEvent extends SessionStoreEvent {
  const SessionStoreRegisteredEvent(this.sessionId, this.codeHash);
  final String sessionId;
  final String codeHash;
}

/// A host session was closed or expired.
final class SessionStoreSessionClosedEvent extends SessionStoreEvent {
  const SessionStoreSessionClosedEvent(this.sessionId, this.reason);
  final String sessionId;
  final String reason;
}

/// A single-use grant was claimed.
final class SessionStoreGrantClaimedEvent extends SessionStoreEvent {
  const SessionStoreGrantClaimedEvent(this.sessionId, this.grantId);
  final String sessionId;
  final String grantId;
}

/// Default invitation TTL for a private session.
const Duration defaultInvitationTtl = Duration(minutes: 15);

/// Longest invitation TTL a host may request.
const Duration maxInvitationTtl = Duration(hours: 1);

/// Shortest invitation TTL (kept small so tests can exercise expiry).
const Duration minInvitationTtl = Duration(seconds: 1);

/// Default grant lifetime: an approved grant waits this long for the joiner.
const Duration defaultGrantTtl = Duration(seconds: 30);

/// Maximum failed invitation-code lookups per identifier before rate limiting.
const int maxFailedLookupsPerIdentifier = 5;

/// Window over which failed lookup attempts are counted.
const Duration lookupRateWindow = Duration(minutes: 1);
