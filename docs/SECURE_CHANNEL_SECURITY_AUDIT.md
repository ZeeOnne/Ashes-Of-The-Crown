# Secure Channel Security Audit — Milestone 8 (ASC-v1)

Read-only audit of the reconstructed secure channel and its LAN integration. No implementation changes were made.

## Scope

`secure_channel.dart`, `crypto_helpers.dart`, `protocol.dart`, `message_framer.dart`, `lan_host_server.dart`, `lan_client_connection.dart`, join-grant handling, secure-channel tests, protocol docs, `DEVELOPMENT_PROGRESS.md`.

## Test result

`flutter test test/infrastructure/networking/secure_channel_test.dart`: **9 tests passed** (crypto helpers + SecureByteLink handshake/data/rejection cases). Baseline suite reported separately by project.

## Findings

### Medium

1. **Join-grant single-use is not atomic across resolve/consume.** `resolveJoinGrant` and `consumeJoinGrant` are separate calls; under concurrent connections two clients presenting the same grant id can both resolve it before either consumes it. Impact: grant reuse / replay window. Smallest safe correction: make the resolver's `consumeJoinGrant` idempotent and have `resolveJoinGrant` return `null` for already-consumed grants atomically (compare-and-set in the embedding grant table). Evidence: server handshake in `secure_channel.dart` resolves then consumes after CLIENT_FINISHED.

2. **Grant expiration checked only after resolve and uses host clock.** `now().isAfter(grant.expiresAt)` relies on host time; a skewed resolver clock extends validity. Impact: minor. Correction: ensure resolver rejects expired grants inside `resolveJoinGrant` and document clock assumption.

### Low

3. **No explicit maximum framed message size.** `MessageFramer` must enforce a cap to prevent memory exhaustion; verify framer limits. Impact: DoS via huge length prefix. Correction: enforce configured max frame (e.g. 64 KiB) in framer and secure channel.

4. **Sequence counter exhaustion not handled.** `_sendSeq` is an int; at 2^64 reuse would violate nonce uniqueness. Impact: theoretical. Correction: destroy channel before counter wrap (not reachable in practice).

5. **Error messages include grant ids / exceptions.** `_fail` propagates exception text; ensure no secrets logged. Impact: information leakage in logs. Correction: audit logging sites; keep join secrets out of exception messages (already the case).

### Informational

6. Handshake transcript includes client/server hellos; keys bind join secret into IKM and transcript hash as salt. Downgrade resistance depends on both sides enforcing ASC-v1 constants (observed).
7. X25519 ephemeral keys destroyed after handshake; shared secret extracted to bytes then used. Acceptable.
8. Ed25519 signature binds clientEphemeralPub, hostEphemeralPub, hostIdentityPub, grantId; client verifies fingerprint when provided.
9. ChaCha20-Poly1305 nonce = 4 zero bytes || 8-byte BE seq; unique per direction; strict in-order receive rejects replay/duplicate/out-of-order.
10. Tag failures call `_fail` and destroy transport; no plaintext delivered after failure.
11. Host/client role separation: host holds identity private key and grant resolver; client never signs.

## Remaining assumptions

- Host clock is trusted for grant expiry.
- Out-of-band delivery of host identity public key / fingerprint is authentic.
- Join secret entropy is provided by embedding app (32 bytes).
- Grant resolver atomicity is provided in-process by `AtomicJoinGrantStore`; cross-isolate/persistent storage still needs a transactional CAS.
- No replay protection across separate channel instances beyond single-use grants.

## Suitability

Implementation is suitable for further controlled testing on trusted LANs, provided grant resolver atomicity and framer size limits are addressed. Not suitable for internet/untrusted networks or production certification without those corrections and external review.

## Remediation status (Milestone 8A)
- `claimJoinGrant` interface existed but was not used by the handshake (server used resolve + consume); corrected in Milestone 8B.
- Expiry enforced inside claim.
- maxFrameBytes reduced to 64 KiB.
- Send sequence exhaustion guard added.
- Tests: 439 passed, analyze clean.

## Remediation status (Milestone 8B)
- Atomic claim implemented in `AtomicJoinGrantStore`; handshake uses it before proof verification.
- Expiry checked during the atomic claim using the host clock.
- Sequence exhaustion guards (send + receive) added; fail closed before wrap/nonce reuse.
- Concurrency tests against the concrete resolver added.
- Tests: 449 passed, analyze clean, Windows release build succeeded.

## Milestone 8B: Resolver Integration & Final Security Verification

### Concrete resolver implementation and atomicity mechanism
- `LanHostServer` does not use a `JoinGrantResolver`; the secure channel (`SecureByteLink.acceptServer`) is the only consumer.
- Implemented `AtomicJoinGrantStore` (`lib/infrastructure/networking/join_grant_store.dart`), an in-memory `JoinGrantResolver` whose `claimJoinGrant` performs a synchronous read-check-remove with no `await` in between. On a single Dart isolate's event loop this is atomic with respect to concurrent handshakes, so two connections cannot claim the same grant.
- Cross-isolate or persistent storage would require a transactional compare-and-set (e.g. `UPDATE ... WHERE state = 'active'` and checking the affected row count); that is a remaining limitation, not implemented.

### Handshake lifecycle
- The server now calls `claimJoinGrant(grantId, now())` once at the start of `_performServerHandshake`, before verifying the join-secret proof. The claim is permanent (no release), so a failed proof still consumes the grant and prevents replay.
- Expiry is checked inside the claim using the host's trusted `now()` (exclusive: valid only while `now.isBefore(expiresAt)`).
- `consumeJoinGrant` is no longer called separately.

### Sequence exhaustion
- `SecureByteLink` now carries separate exclusive send/receive sequence boundaries (default `0x7FFFFFFFFFFFFFFF` = 2^63-1, the largest positive Dart int, far below the 2^64 nonce space).
- The boundary is injectable (`sendSequenceLimit`/`receiveSequenceLimit`) for deterministic tests only; production uses the default maximum and is not weakened.
- Send and receive paths fail closed before the counter reaches the boundary, destroy the channel, and refuse further `add`/`flush` afterward. The receive limit sets a flag so the next frame is rejected (and the channel destroyed) before decryption/nonce reuse.
- `add`/`flush` throw `SecureChannelException('Channel destroyed')` after destruction, and `flush` tolerates a failing closed channel.

### Clock trust
- Grant expiry depends on the host's trusted clock (the injected `now()`; production uses `DateTime.now()`). The client clock is never used. No clock-synchronization infrastructure was added; hosts are expected to run NTP/OS time discipline.
- Boundary-time grants (exactly at `expiresAt`) are rejected; grants one microsecond before expiry are accepted.

### Concurrency test results
- 8 simultaneous client handshakes against one `AtomicJoinGrantStore` with a single grant: exactly one succeeded, 7 failed, store left with 0 active / 1 consumed.
- Direct store test: a second `claimJoinGrant` after a successful claim returns `null`.

### Sequence exhaustion test results
- Send boundary (limit 5): 4 application messages delivered, the 5th fails before any frame is produced; no further frames arrive; channel destroyed.
- Receive boundary (limit 5): 4 application messages delivered, the 5th is dropped and the channel destroyed before its plaintext is delivered; no further messages can be sent.
- Destroyed channel refuses `add`/`flush` and sends no further frames.
- Default (production) limit: 200 messages each way succeed, confirming the limit is not weakened.

### Test counts and verification
- Focused secure-channel tests: 19 passed.
- Full test suite: 449 passed (up from 439).
- `flutter analyze`: No issues found.
- `dart format`: 3 changed files formatted, no remaining changes.
- Windows release build: succeeded (`build\windows\x64\runner\Release\ashes_of_the_crown.exe`).

### Remaining security limitations
- Atomicity is per-isolate only; cross-isolate/persistent storage needs a transactional CAS.
- Host clock must be trusted; no clock synchronization infrastructure.
- Out-of-band delivery of the host identity public key/fingerprint is assumed authentic.
- Join-secret entropy is provided by the embedding app (32 bytes).
- No replay protection across separate channel instances beyond single-use grants.
- Internet deployment, public endpoints, NAT traversal, relay services, and production hosting were not started.
