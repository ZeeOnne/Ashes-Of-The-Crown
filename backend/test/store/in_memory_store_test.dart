import 'dart:convert';

import 'package:ashes_signaling/ashes_signaling.dart';
import 'package:test/test.dart';

const _validCode = 'ABCDEFGHJKMNPQRSTV';

SessionRegistration _registration({
  String sessionId = 'session-1',
  String invitationCode = _validCode,
  int maxPlayers = 4,
  int currentPlayers = 1,
  int invitationTtlSec = 60,
}) {
  return SessionRegistration(
    sessionId: sessionId,
    invitationCode: invitationCode,
    invitationTtlSec: invitationTtlSec,
    maxPlayers: maxPlayers,
    currentPlayers: currentPlayers,
    hostIdentityPublicKey: base64UrlEncode(List<int>.filled(32, 0)),
    directEndpoints: const <DirectEndpoint>[
      DirectEndpoint(host: '127.0.0.1', port: 50001),
    ],
  );
}

void main() {
  group('InMemorySessionStore', () {
    test('registers a session and resolves it by code hash', () async {
      final store = InMemorySessionStore();
      final codeHash = hashInvitationCode(_validCode);

      final registerResult = await store.registerSession(
        _registration(sessionId: 'session-1'),
      );
      expect(registerResult.accepted, isTrue);
      final receipt = registerResult.value!;
      expect(receipt.sessionId, 'session-1');

      final resolved = await store.resolveSession(codeHash);
      expect(resolved, isNotNull);
      expect(resolved!.sessionId, 'session-1');
      expect(resolved.codeHash, codeHash);
      expect(resolved.isJoinableAt(DateTime.now()), isTrue);
    });

    test('returns null for an unknown code hash', () async {
      final store = InMemorySessionStore();
      final resolved = await store.resolveSession(hashInvitationCode('nope'));
      expect(resolved, isNull);
    });

    test('rejects a duplicate session id', () async {
      final store = InMemorySessionStore();
      final reg = _registration(sessionId: 'session-dup');
      await store.registerSession(reg);
      final second = await store.registerSession(reg);
      expect(second.accepted, isFalse);
      expect(second.error!.code, SignalingErrorCode.sessionAlreadyExists);
    });

    test('rejects a duplicate invitation code', () async {
      final store = InMemorySessionStore();
      await store.registerSession(_registration(sessionId: 's1'));
      final second = await store.registerSession(
        _registration(sessionId: 's2'),
      );
      expect(second.accepted, isFalse);
      expect(second.error!.code, SignalingErrorCode.sessionAlreadyExists);
    });

    test(
      'expired sessions are not joinable and are removed by expireSessions',
      () async {
        var now = DateTime(2026, 1, 1);
        final store = InMemorySessionStore(now: () => now);
        await store.registerSession(
          _registration(sessionId: 'session-exp', invitationTtlSec: 5),
        );

        final resolved = await store.resolveSession(
          hashInvitationCode(_validCode),
        );
        expect(resolved, isNotNull);

        now = now.add(const Duration(seconds: 10));
        final expired = await store.expireSessions();
        expect(expired, contains('session-exp'));
        expect(
          await store.resolveSession(hashInvitationCode(_validCode)),
          isNull,
        );
      },
    );

    test('full sessions are not joinable', () async {
      final store = InMemorySessionStore();
      await store.registerSession(
        _registration(
          sessionId: 'session-full',
          maxPlayers: 2,
          currentPlayers: 2,
        ),
      );
      final full = await store.resolveSession(hashInvitationCode(_validCode));
      expect(full, isNull);
    });

    test('closed sessions are not joinable', () async {
      final store = InMemorySessionStore();
      await store.registerSession(_registration(sessionId: 'session-closed2'));
      await store.closeSession('session-closed2');
      final closed = await store.resolveSession(hashInvitationCode(_validCode));
      expect(closed, isNull);
    });

    test('heartbeat extends expiry', () async {
      var now = DateTime(2026, 1, 1);
      final store = InMemorySessionStore(now: () => now);
      await store.registerSession(
        _registration(sessionId: 'session-hb', invitationTtlSec: 5),
      );

      final before = await store.resolveSession(hashInvitationCode(_validCode));
      expect(before!.expiresAt, now.add(const Duration(seconds: 5)));

      now = now.add(const Duration(seconds: 2));
      final ok = await store.heartbeat(
        'session-hb',
        ttl: const Duration(minutes: 10),
      );
      expect(ok, isTrue);

      final after = await store.resolveSession(hashInvitationCode(_validCode));
      expect(after!.expiresAt, now.add(const Duration(minutes: 10)));
    });

    test('heartbeat returns false for unknown session', () async {
      final store = InMemorySessionStore();
      final ok = await store.heartbeat('nope', ttl: const Duration(seconds: 5));
      expect(ok, isFalse);
    });

    test('grant staging and atomic single claim', () async {
      final store = InMemorySessionStore();
      await store.registerSession(_registration(sessionId: 'session-grant'));
      final grant = JoinGrant(
        grantId: 'grant-1',
        sessionId: 'session-grant',
        joinSecret: 'secret',
        expiresAt: DateTime(2026, 2, 1),
      );

      final staged = await store.stageGrant(grant);
      expect(staged.accepted, isTrue);

      final now = DateTime(2026, 1, 1);
      final claimed1 = await store.claimGrant('grant-1', now);
      expect(claimed1, isNotNull);
      final claimed2 = await store.claimGrant('grant-1', now);
      expect(claimed2, isNull);
    });

    test('expired grant cannot be claimed', () async {
      final store = InMemorySessionStore();
      await store.registerSession(_registration(sessionId: 'session-g2'));
      final grant = JoinGrant(
        grantId: 'grant-exp',
        sessionId: 'session-g2',
        joinSecret: 'secret',
        expiresAt: DateTime(2026, 1, 1),
      );
      await store.stageGrant(grant);
      final claimed = await store.claimGrant('grant-exp', DateTime(2026, 2, 1));
      expect(claimed, isNull);
    });

    test('rate limiting triggers after max failed lookups', () async {
      final store = InMemorySessionStore();
      final id = 'ip-1';
      for (var i = 0; i < maxFailedLookupsPerIdentifier - 1; i++) {
        expect(await store.recordFailedLookup(id), isFalse);
      }
      expect(await store.recordFailedLookup(id), isTrue);
      expect(await store.isRateLimited(id), isTrue);
    });

    test('session count tracks registrations', () async {
      final store = InMemorySessionStore();
      expect(store.sessionCount, 0);
      await store.registerSession(_registration(sessionId: 's-a'));
      await store.registerSession(
        _registration(sessionId: 's-b', invitationCode: 'BCDEFGHJKMNPQRSTV'),
      );
      expect(store.sessionCount, 2);
    });
  });

  group('SignalingErrorCode status mapping', () {
    test('maps error codes to HTTP statuses', () {
      expect(statusCodeFor(SignalingErrorCode.rateLimited), 429);
      expect(statusCodeFor(SignalingErrorCode.sessionNotFound), 404);
      expect(statusCodeFor(SignalingErrorCode.lobbyFull), 409);
      expect(statusCodeFor(SignalingErrorCode.internalError), 500);
      expect(statusCodeFor(SignalingErrorCode.invalidRequest), 400);
    });
  });
}
