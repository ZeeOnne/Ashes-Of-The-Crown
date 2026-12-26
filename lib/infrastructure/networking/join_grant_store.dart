
import 'secure_channel.dart';

/// In-memory, single-use join grant store with atomic compare-and-remove claims.
///
/// The store is the backing store for the secure-channel handshake. A claim is a
/// synchronous read-check-remove with no `await` in between, so concurrent
/// handshakes running on the same Dart isolate cannot both observe and claim the
/// same grant: the first claim removes it and every later claim returns `null`.
///
/// This atomicity is scoped to one isolate. Sharing the store across isolates,
/// or persisting it to a database/process, requires a transactional compare-and-
/// set (for example an `UPDATE ... WHERE state = 'active'` statement whose
/// affected-row count is checked) because Dart isolates do not share this map.
/// The secure-channel server uses one resolver per host process/isolate.
///
/// Expiry is evaluated with the supplied `now` and is exclusive: a grant is
/// valid only while `now.isBefore(expiresAt)`. A grant at exactly
/// [JoinGrant.expiresAt] is already expired and is rejected. The handshake
/// claims before verifying the join-secret proof and never releases a claim, so
/// a failed authentication still consumes the grant and prevents replay.
class AtomicJoinGrantStore implements JoinGrantResolver {
  AtomicJoinGrantStore([Iterable<JoinGrant> grants = const <JoinGrant>[]]) {
    for (final grant in grants) {
      _grants[grant.grantId] = grant;
    }
  }

  final Map<String, JoinGrant> _grants = <String, JoinGrant>{};
  final Set<String> _consumed = <String>{};
  final Map<String, int> _failures = <String, int>{};

  /// Number of grants that have not been claimed and have not expired.
  int get activeGrantCount => _grants.length;

  /// Number of grants that have been claimed or consumed.
  int get consumedCount => _consumed.length;

  /// Whether [grantId] has been claimed or consumed.
  bool isConsumed(String grantId) => _consumed.contains(grantId);

  /// Number of failed authorisation attempts recorded per grant id.
  Map<String, int> get failures => Map<String, int>.unmodifiable(_failures);

  /// Resolves a grant for diagnostics or non-authorising lookups.
  ///
  /// This is not used for authorisation by the handshake; [claimJoinGrant] is
  /// the atomic operation. Returns `null` for unknown or expired grants.
  @override
  JoinGrant? resolveJoinGrant(String grantId) {
    final grant = _grants[grantId];
    if (grant == null) return null;
    if (!_isUnexpired(grant, DateTime.now())) return null;
    return grant;
  }

  /// Stages a single-use join grant so it can be claimed later.
  ///
  /// Returns `false` when [grant.grantId] has already been consumed, so a
  /// consumed grant can never be re-staged. Otherwise stores the grant
  /// (replacing any unclaimed prior entry with the same id) and returns `true`.
  bool stageGrant(JoinGrant grant) {
    if (_consumed.contains(grant.grantId)) return false;
    _grants[grant.grantId] = grant;
    return true;
  }

  ///
  /// The check-and-remove is synchronous and contains no asynchronous gap, so
  /// it is atomic with respect to every other claim in this isolate. Returns
  /// the grant only when it exists, has not expired at [now], and has not been
  /// claimed before; otherwise returns `null`. A successful claim is permanent:
  /// there is no release path.
  @override
  JoinGrant? claimJoinGrant(String grantId, DateTime now) {
    final grant = _grants[grantId];
    if (grant == null) return null;
    if (!_isUnexpired(grant, now)) return null;
    _grants.remove(grantId);
    _consumed.add(grantId);
    return grant;
  }

  /// Marks [grantId] as consumed. Idempotent; unknown ids are ignored.
  @override
  void consumeJoinGrant(String grantId) {
    if (_grants.remove(grantId) != null) _consumed.add(grantId);
  }

  /// Records a failed authorisation attempt for [grantId].
  @override
  void recordJoinGrantFailure(String grantId) {
    _failures[grantId] = (_failures[grantId] ?? 0) + 1;
  }

  bool _isUnexpired(JoinGrant grant, DateTime now) =>
      now.isBefore(grant.expiresAt);
}
