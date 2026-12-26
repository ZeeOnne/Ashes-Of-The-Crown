import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/join_grant_store.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/secure_channel.dart';
import 'package:flutter_test/flutter_test.dart';

/// A test server that records the outcome of every incoming handshake so a
/// test can assert exactly one winner among concurrent connections.
class _GrantServer {
  _GrantServer({
    required this.server,
    required this.outcomes,
    required this.now,
    required this.sendSequenceLimit,
    required this.receiveSequenceLimit,
    required this.grants,
  });

  final ServerSocket server;
  final List<Completer<Object>> outcomes;
  final DateTime Function() now;
  final int? sendSequenceLimit;
  final int? receiveSequenceLimit;
  final AtomicJoinGrantStore grants;

  Future<Object> nextOutcome() {
    if (outcomes.isEmpty) {
      return Future.error(
        StateError('No incoming handshake outcome was queued'),
      );
    }
    return outcomes.removeAt(0).future;
  }

  Future<SecureByteLink> connectClient({
    required String grantId,
    required Uint8List joinSecret,
    required HostIdentity identity,
  }) async {
    final raw = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    return SecureByteLink.connectClient(
      socket: raw,
      grantId: grantId,
      joinSecret: joinSecret,
      hostIdentityPublicKey: identity.publicKeyBytes,
      timeout: const Duration(seconds: 3),
      sendSequenceLimit: sendSequenceLimit,
      receiveSequenceLimit: receiveSequenceLimit,
    );
  }

  Future<void> close() async {
    for (final outcome in outcomes) {
      if (!outcome.isCompleted) {
        outcome.completeError(
          const SecureChannelException('Server closed before handshake'),
        );
      }
    }
    await server.close();
  }
}

Future<_GrantServer> _startGrantServer({
  required HostIdentity identity,
  required AtomicJoinGrantStore grants,
  DateTime Function()? now,
  int? sendSequenceLimit,
  int? receiveSequenceLimit,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final outcomes = <Completer<Object>>[];
  final effectiveNow = now ?? DateTime.now;
  server.listen((socket) {
    final outcome = Completer<Object>();
    outcomes.add(outcome);
    unawaited(() async {
      try {
        final link = await SecureByteLink.acceptServer(
          socket: socket,
          identity: identity,
          grants: grants,
          now: effectiveNow,
          timeout: const Duration(seconds: 3),
          sendSequenceLimit: sendSequenceLimit,
          receiveSequenceLimit: receiveSequenceLimit,
        );
        outcome.complete(link);
      } catch (error) {
        outcome.complete(error);
      }
    }());
  });
  addTearDown(server.close);
  return _GrantServer(
    server: server,
    outcomes: outcomes,
    now: effectiveNow,
    sendSequenceLimit: sendSequenceLimit,
    receiveSequenceLimit: receiveSequenceLimit,
    grants: grants,
  );
}

class _ChannelPair {
  _ChannelPair({
    required this.host,
    required this.client,
    required this.server,
  });

  final SecureByteLink host;
  final SecureByteLink client;
  final ServerSocket server;

  Future<void> dispose() async {
    host.destroy();
    client.destroy();
    await server.close();
  }
}

Future<_ChannelPair> _openPair({
  required HostIdentity identity,
  required AtomicJoinGrantStore grants,
  required JoinGrant grant,
  DateTime Function()? now,
  int? sendSequenceLimit,
  int? receiveSequenceLimit,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = Completer<SecureByteLink>();
  final effectiveNow = now ?? DateTime.now;
  final subscription = server.listen((socket) {
    unawaited(() async {
      try {
        final link = await SecureByteLink.acceptServer(
          socket: socket,
          identity: identity,
          grants: grants,
          now: effectiveNow,
          timeout: const Duration(seconds: 3),
          sendSequenceLimit: sendSequenceLimit,
          receiveSequenceLimit: receiveSequenceLimit,
        );
        if (!accepted.isCompleted) accepted.complete(link);
      } catch (error) {
        if (!accepted.isCompleted) accepted.completeError(error);
      }
    }());
  });
  addTearDown(subscription.cancel);
  addTearDown(server.close);

  final raw = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
  final client = await SecureByteLink.connectClient(
    socket: raw,
    grantId: grant.grantId,
    joinSecret: grant.joinSecret,
    hostIdentityPublicKey: identity.publicKeyBytes,
    timeout: const Duration(seconds: 3),
    sendSequenceLimit: sendSequenceLimit,
    receiveSequenceLimit: receiveSequenceLimit,
  );
  final host = await accepted.future.timeout(const Duration(seconds: 3));
  addTearDown(client.destroy);
  addTearDown(host.destroy);
  return _ChannelPair(host: host, client: client, server: server);
}

Future<void> _waitUntil(bool Function() condition, {Duration? timeout}) async {
  final deadline = DateTime.now().add(timeout ?? const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Condition was not met before the timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  group('crypto helpers', () {
    test('HKDF-SHA256 matches RFC 5869 test case 1', () {
      final ikm = List<int>.filled(22, 0x0b);
      const salt = <int>[
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, //
        0x0b, 0x0c,
      ];
      const info = <int>[
        0xf0,
        0xf1,
        0xf2,
        0xf3,
        0xf4,
        0xf5,
        0xf6,
        0xf7,
        0xf8,
        0xf9,
      ];
      final okm = hkdfSha256(
        inputKeyMaterial: ikm,
        salt: salt,
        info: info,
        outputLength: 42,
      );
      const expected =
          '3cb25f25faacd57a90434f64d0362f2a'
          '2d2d0a90cf1a5a4c5db02d56ecc4c5bf'
          '34007208d5b887185865';
      expect(
        okm.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        expected,
      );
    });

    test('SHA-256 and HMAC-SHA256 match known vectors', () {
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      // RFC 4231 test case 1.
      final mac = hmacSha256(
        List<int>.filled(20, 0x0b),
        utf8.encode('Hi There'),
      );
      expect(
        mac.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
      );
    });

    test('constant-time comparison is length safe', () {
      expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 3]), isTrue);
      expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 4]), isFalse);
      expect(constantTimeEquals(<int>[1, 2], <int>[1, 2, 3]), isFalse);
      expect(constantTimeEquals(<int>[], <int>[]), isTrue);
    });

    test('secret encoding round-trips and rejects wrong lengths', () {
      final bytes = secureRandomBytes(32);
      final encoded = encodeSecret(bytes);
      expect(decodeSecret(encoded, expectedLength: 32), bytes);
      expect(decodeSecret(encoded, expectedLength: 16), isNull);
      expect(decodeSecret('not base64!!'), isNull);
      expect(decodeSecret(42, expectedLength: 32), isNull);
    });
  });

  group('SecureByteLink', () {
    late HostIdentity identity;
    late JoinGrant grant;
    late AtomicJoinGrantStore grants;

    setUp(() async {
      identity = await HostIdentity.generate();
      final now = DateTime.now();
      grant = JoinGrant(
        grantId: 'req-0123456789abcdef0123456789abcdef',
        displayName: 'Joiner',
        joinSecret: secureRandomBytes(32),
        expiresAt: now.add(const Duration(seconds: 30)),
      );
      grants = AtomicJoinGrantStore(<JoinGrant>[grant]);
    });

    Future<void> pumpEventQueue() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('authenticates, encrypts and exchanges data both ways', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final accepted = Completer<SecureByteLink>();
      final serverSub = server.listen((socket) {
        unawaited(() async {
          try {
            accepted.complete(
              await SecureByteLink.acceptServer(
                socket: socket,
                identity: identity,
                grants: grants,
                now: DateTime.now,
                timeout: const Duration(seconds: 4),
              ),
            );
          } catch (error, stack) {
            if (!accepted.isCompleted) accepted.completeError(error, stack);
          }
        }());
      });
      addTearDown(serverSub.cancel);

      final raw = await Socket.connect(
        InternetAddress.loopbackIPv4,
        server.port,
      );
      final client = await SecureByteLink.connectClient(
        socket: raw,
        grantId: grant.grantId,
        joinSecret: grant.joinSecret,
        hostIdentityPublicKey: identity.publicKeyBytes,
        expectedFingerprint: identity.fingerprint,
        timeout: const Duration(seconds: 4),
      );
      final host = await accepted.future;
      addTearDown(client.destroy);
      addTearDown(host.destroy);
      expect(grants.isConsumed(grant.grantId), isTrue);
      expect(grants.activeGrantCount, 0);

      final hostReceived = Completer<List<int>>();
      final clientReceived = Completer<List<int>>();
      final hostBytes = <int>[];
      final clientBytes = <int>[];
      host.incoming.listen((data) {
        hostBytes.addAll(data);
        if (hostBytes.length >= 11 && !hostReceived.isCompleted) {
          hostReceived.complete(List<int>.from(hostBytes));
        }
      }, onError: (_) {});
      client.incoming.listen((data) {
        clientBytes.addAll(data);
        if (clientBytes.length >= 12 && !clientReceived.isCompleted) {
          clientReceived.complete(List<int>.from(clientBytes));
        }
      }, onError: (_) {});

      client.add(utf8.encode('hello host!'));
      await client.flush();
      host.add(utf8.encode('hello client'));
      await host.flush();

      expect(
        utf8.decode(
          await hostReceived.future.timeout(const Duration(seconds: 4)),
        ),
        'hello host!',
      );
      expect(
        utf8.decode(
          await clientReceived.future.timeout(const Duration(seconds: 4)),
        ),
        'hello client',
      );
    });

    test(
      'rejects a joiner that does not know the join secret and consumes it',
      () async {
        final server = await _startGrantServer(
          identity: identity,
          grants: grants,
        );

        final wrong = server.connectClient(
          grantId: grant.grantId,
          joinSecret: secureRandomBytes(32),
          identity: identity,
        );
        await expectLater(wrong, throwsA(anything));
        expect(await server.nextOutcome(), isA<SecureChannelException>());
        expect(grants.isConsumed(grant.grantId), isTrue);
        expect(grants.activeGrantCount, 0);

        // The failed proof must not release the claim for a retry.
        final retry = server.connectClient(
          grantId: grant.grantId,
          joinSecret: grant.joinSecret,
          identity: identity,
        );
        await expectLater(retry, throwsA(anything));
        expect(await server.nextOutcome(), isA<SecureChannelException>());
        expect(grants.activeGrantCount, 0);
      },
    );

    test('rejects an unknown grant id and an expired grant', () async {
      serverFailure() async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final result = Completer<Object>();
        server.listen((socket) {
          unawaited(() async {
            try {
              result.complete(
                await SecureByteLink.acceptServer(
                  socket: socket,
                  identity: identity,
                  grants: grants,
                  now: DateTime.now,
                  timeout: const Duration(seconds: 2),
                ),
              );
            } catch (error) {
              result.complete(error);
            }
          }());
        });
        final raw = await Socket.connect(
          InternetAddress.loopbackIPv4,
          server.port,
        );
        try {
          await SecureByteLink.connectClient(
            socket: raw,
            grantId: 'req-unknown',
            joinSecret: grant.joinSecret,
            hostIdentityPublicKey: identity.publicKeyBytes,
            timeout: const Duration(seconds: 2),
          );
          fail('Expected the handshake to fail.');
        } on SecureChannelException {
          // Expected.
        }
        await pumpEventQueue();
        final outcome = await result.future.timeout(const Duration(seconds: 4));
        await server.close();
        return outcome;
      }

      expect(await serverFailure(), isA<SecureChannelException>());

      final expired = JoinGrant(
        grantId: 'req-expired',
        displayName: 'Late',
        joinSecret: secureRandomBytes(32),
        expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );
      grants = AtomicJoinGrantStore(<JoinGrant>[grant, expired]);
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final result = Completer<Object>();
      server.listen((socket) {
        unawaited(() async {
          try {
            result.complete(
              await SecureByteLink.acceptServer(
                socket: socket,
                identity: identity,
                grants: grants,
                now: DateTime.now,
                timeout: const Duration(seconds: 2),
              ),
            );
          } catch (error) {
            result.complete(error);
          }
        }());
      });
      final raw = await Socket.connect(
        InternetAddress.loopbackIPv4,
        server.port,
      );
      await expectLater(
        SecureByteLink.connectClient(
          socket: raw,
          grantId: expired.grantId,
          joinSecret: expired.joinSecret,
          hostIdentityPublicKey: identity.publicKeyBytes,
          timeout: const Duration(seconds: 2),
        ),
        throwsA(isA<SecureChannelException>()),
      );
      await pumpEventQueue();
      expect(await result.future, isA<SecureChannelException>());
    });

    test(
      'rejects a host identity that does not match the fingerprint',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen((socket) {
          unawaited(() async {
            try {
              await SecureByteLink.acceptServer(
                socket: socket,
                identity: identity,
                grants: grants,
                now: DateTime.now,
                timeout: const Duration(seconds: 2),
              );
            } catch (_) {
              // Expected: the client aborts because the fingerprint is wrong.
            }
          }());
        });
        final raw = await Socket.connect(
          InternetAddress.loopbackIPv4,
          server.port,
        );
        await expectLater(
          SecureByteLink.connectClient(
            socket: raw,
            grantId: grant.grantId,
            joinSecret: grant.joinSecret,
            hostIdentityPublicKey: identity.publicKeyBytes,
            expectedFingerprint: '0000-0000-0000-0000',
            timeout: const Duration(seconds: 2),
          ),
          throwsA(isA<SecureChannelException>()),
        );
      },
    );

    test(
      'replayed handshake bytes are rejected after the grant is consumed',
      () async {
        final certifier = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(certifier.close);
        // Capture the client's handshake bytes by acting as a TCP proxy to a
        // real host, then replay them to the host after the first success.
        final hostServer = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(hostServer.close);
        hostServer.listen((socket) {
          unawaited(() async {
            try {
              await SecureByteLink.acceptServer(
                socket: socket,
                identity: identity,
                grants: grants,
                now: DateTime.now,
                timeout: const Duration(seconds: 3),
              );
            } catch (_) {
              // Later replayed connections are expected to fail here.
            }
          }());
        });

        final capturedClientHello = <int>[];
        late Socket hostSide;
        final hostConnected = Completer<void>();
        certifier.listen((clientSocket) async {
          hostSide = await Socket.connect(
            InternetAddress.loopbackIPv4,
            hostServer.port,
          );
          hostConnected.complete();
          clientSocket.listen((data) {
            capturedClientHello.addAll(data);
            hostSide.add(data);
          });
          hostSide.listen(clientSocket.add);
        });

        final raw = await Socket.connect(
          InternetAddress.loopbackIPv4,
          certifier.port,
        );
        final link = await SecureByteLink.connectClient(
          socket: raw,
          grantId: grant.grantId,
          joinSecret: grant.joinSecret,
          hostIdentityPublicKey: identity.publicKeyBytes,
          timeout: const Duration(seconds: 4),
        );
        await hostConnected.future;
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (!grants.isConsumed(grant.grantId) &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        link.destroy();
        hostSide.destroy();
        expect(grants.isConsumed(grant.grantId), isTrue);
        expect(grants.activeGrantCount, 0);

        // Replaying the captured first handshake frame must fail because the
        // single-use grant is gone.
        final replay = await Socket.connect(
          InternetAddress.loopbackIPv4,
          hostServer.port,
        );
        final closed = Completer<void>();
        replay.listen(
          (_) {},
          onDone: () {
            if (!closed.isCompleted) closed.complete();
          },
          onError: (Object _) {
            if (!closed.isCompleted) closed.complete();
          },
        );
        replay.add(capturedClientHello);
        await replay.flush();
        await closed.future.timeout(const Duration(seconds: 4));
      },
    );
  });

  group('AtomicJoinGrantStore', () {
    late JoinGrant grant;
    late DateTime fixedNow;

    setUp(() {
      fixedNow = DateTime.utc(2026, 1, 1, 12);
      grant = JoinGrant(
        grantId: 'req-store',
        displayName: 'Store',
        joinSecret: secureRandomBytes(32),
        expiresAt: fixedNow.add(const Duration(minutes: 5)),
      );
    });

    test('claim is one-time and removes the grant atomically', () {
      final store = AtomicJoinGrantStore(<JoinGrant>[grant]);
      final first = store.claimJoinGrant(grant.grantId, fixedNow);
      expect(first, isNotNull);
      expect(first!.grantId, grant.grantId);
      expect(store.claimJoinGrant(grant.grantId, fixedNow), isNull);
      expect(store.activeGrantCount, 0);
      expect(store.consumedCount, 1);
      expect(store.isConsumed(grant.grantId), isTrue);
    });

    test(
      'rejects expired grants and accepts them before the exclusive boundary',
      () {
        final atBoundary = JoinGrant(
          grantId: 'req-boundary',
          displayName: 'Boundary',
          joinSecret: secureRandomBytes(32),
          expiresAt: fixedNow,
        );
        final store = AtomicJoinGrantStore(<JoinGrant>[atBoundary]);
        expect(store.claimJoinGrant(atBoundary.grantId, fixedNow), isNull);
        expect(store.activeGrantCount, 1);
        expect(
          store.claimJoinGrant(
            atBoundary.grantId,
            fixedNow.subtract(const Duration(microseconds: 1)),
          ),
          isNotNull,
        );
        expect(store.claimJoinGrant(atBoundary.grantId, fixedNow), isNull);
        expect(store.activeGrantCount, 0);
      },
    );

    test('rejects unknown grants without consuming them', () {
      final store = AtomicJoinGrantStore(<JoinGrant>[grant]);
      expect(store.claimJoinGrant('unknown', fixedNow), isNull);
      expect(store.activeGrantCount, 1);
      expect(store.isConsumed('unknown'), isFalse);
    });

    test('consume is idempotent and failures are counted', () {
      final store = AtomicJoinGrantStore(<JoinGrant>[grant]);
      store.consumeJoinGrant(grant.grantId);
      store.consumeJoinGrant(grant.grantId);
      expect(store.activeGrantCount, 0);
      expect(store.consumedCount, 1);
      store.recordJoinGrantFailure(grant.grantId);
      store.recordJoinGrantFailure(grant.grantId);
      expect(store.failures[grant.grantId], 2);
    });
  });

  group('grant concurrency and expiry', () {
    late HostIdentity identity;

    setUp(() async => identity = await HostIdentity.generate());

    test('concurrent handshakes with one grant: exactly one wins', () async {
      final grant = JoinGrant(
        grantId: 'req-race',
        displayName: 'Race',
        joinSecret: secureRandomBytes(32),
        expiresAt: DateTime.now().add(const Duration(seconds: 30)),
      );
      final store = AtomicJoinGrantStore(<JoinGrant>[grant]);
      const clientCount = 8;
      final server = await _startGrantServer(identity: identity, grants: store);

      final sockets = <Socket>[];
      for (var i = 0; i < clientCount; i++) {
        sockets.add(
          await Socket.connect(
            InternetAddress.loopbackIPv4,
            server.server.port,
          ),
        );
      }
      final clients = sockets.map((raw) async {
        try {
          return await SecureByteLink.connectClient(
            socket: raw,
            grantId: grant.grantId,
            joinSecret: grant.joinSecret,
            hostIdentityPublicKey: identity.publicKeyBytes,
            timeout: const Duration(seconds: 5),
          );
        } catch (error) {
          raw.destroy();
          rethrow;
        }
      }).toList();

      final results = await Future.wait(
        clients.map((f) => f.then<Object>((v) => v, onError: (Object e) => e)),
      );
      final outcomes = <Object>[];
      for (var i = 0; i < clientCount; i++) {
        outcomes.add(
          await server.nextOutcome().timeout(const Duration(seconds: 5)),
        );
      }

      expect(results.whereType<SecureByteLink>(), hasLength(1));
      expect(outcomes.whereType<SecureByteLink>(), hasLength(1));
      expect(store.activeGrantCount, 0);
      expect(store.consumedCount, 1);
      expect(store.isConsumed(grant.grantId), isTrue);

      for (final result in results.whereType<SecureByteLink>()) {
        result.destroy();
      }
      for (final outcome in outcomes.whereType<SecureByteLink>()) {
        outcome.destroy();
      }
      await server.close();
    });

    test(
      'honours the host clock and rejects the exact expiry boundary',
      () async {
        final fixedNow = DateTime.utc(2026, 6, 1, 12);

        JoinGrant grantAt(DateTime expiresAt) => JoinGrant(
          grantId: 'req-${expiresAt.microsecondsSinceEpoch}',
          displayName: 'Expiry',
          joinSecret: secureRandomBytes(32),
          expiresAt: expiresAt,
        );

        Future<void> expectCase(
          JoinGrant grant, {
          required bool succeeds,
        }) async {
          final store = AtomicJoinGrantStore(<JoinGrant>[grant]);
          final server = await _startGrantServer(
            identity: identity,
            grants: store,
            now: () => fixedNow,
          );
          final client = server.connectClient(
            grantId: grant.grantId,
            joinSecret: grant.joinSecret,
            identity: identity,
          );
          if (succeeds) {
            final link = await client;
            addTearDown(link.destroy);
            final serverLink = await server.nextOutcome();
            expect(serverLink, isA<SecureByteLink>());
            expect(store.isConsumed(grant.grantId), isTrue);
            expect(store.activeGrantCount, 0);
            (serverLink as SecureByteLink).destroy();
          } else {
            await expectLater(client, throwsA(anything));
            final outcome = await server.nextOutcome();
            expect(outcome, isA<SecureChannelException>());
            expect(store.isConsumed(grant.grantId), isFalse);
          }
        }

        await expectCase(
          grantAt(fixedNow.add(const Duration(minutes: 5))),
          succeeds: true,
        );
        await expectCase(
          grantAt(fixedNow.add(const Duration(milliseconds: 1))),
          succeeds: true,
        );
        await expectCase(grantAt(fixedNow), succeeds: false);
        await expectCase(
          grantAt(fixedNow.subtract(const Duration(milliseconds: 1))),
          succeeds: false,
        );
      },
    );
  });

  group('sequence exhaustion', () {
    late HostIdentity identity;
    late JoinGrant grant;
    late AtomicJoinGrantStore grants;

    setUp(() async {
      identity = await HostIdentity.generate();
      grant = JoinGrant(
        grantId: 'req-seq',
        displayName: 'Seq',
        joinSecret: secureRandomBytes(32),
        expiresAt: DateTime.now().add(const Duration(seconds: 30)),
      );
      grants = AtomicJoinGrantStore(<JoinGrant>[grant]);
    });

    test('send limit fails closed before the boundary and sends no further frames', () async {
      const limit = 5;
      final pair = await _openPair(
        identity: identity,
        grants: grants,
        grant: grant,
        sendSequenceLimit: limit,
      );
      final received = <String>[];
      final closed = Completer<void>();
      pair.host.incoming.listen(
        (data) => received.add(utf8.decode(data)),
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
        onError: (_) {
          if (!closed.isCompleted) closed.complete();
        },
      );

      // Handshake used send sequence 0; application sequences 1..4 are allowed.
      for (var i = 0; i < limit - 1; i++) {
        pair.client.add(utf8.encode('ok-$i'));
        await pair.client.flush();
      }
      await _waitUntil(() => received.length == limit - 1);
      expect(received, hasLength(limit - 1));

      // The next sequence is the exclusive boundary; it must fail before any
      // frame is produced or sent.
      expect(
        () => pair.client.add(utf8.encode('overflow')),
        throwsA(isA<SecureChannelException>()),
      );
      await expectLater(
        pair.client.flush(),
        throwsA(isA<SecureChannelException>()),
      );

      await closed.future.timeout(const Duration(seconds: 3));
      expect(received, hasLength(limit - 1));
      expect(received, isNot(contains('overflow')));
    });

    test('receive limit fails closed before the boundary and delivers no further plaintext', () async {
      const limit = 5;
      final pair = await _openPair(
        identity: identity,
        grants: grants,
        grant: grant,
        receiveSequenceLimit: limit,
      );
      final received = <String>[];
      final closed = Completer<void>();
      pair.client.incoming.listen(
        (data) => received.add(utf8.decode(data)),
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
        onError: (_) {
          if (!closed.isCompleted) closed.complete();
        },
      );

      // Host send sequence 0 is the handshake finished; app sequences 1..4.
      for (var i = 0; i < limit - 1; i++) {
        pair.host.add(utf8.encode('smsg-$i'));
        await pair.host.flush();
      }
      await _waitUntil(() => received.length == limit - 1);

      // The next host frame is at the receive boundary; the client drops it
      // and destroys the channel before delivering it.
      pair.host.add(utf8.encode('overflow'));
      await pair.host.flush();

      await closed.future.timeout(const Duration(seconds: 3));
      expect(received, hasLength(limit - 1));
      expect(received, isNot(contains('overflow')));

      expect(
        () => pair.client.add(utf8.encode('late')),
        throwsA(isA<SecureChannelException>()),
      );
      await expectLater(
        pair.client.flush(),
        throwsA(isA<SecureChannelException>()),
      );
    });

    test('destroy refuses and sends no further plaintext or frames', () async {
      final pair = await _openPair(
        identity: identity,
        grants: grants,
        grant: grant,
      );
      final received = <String>[];
      final closed = Completer<void>();
      pair.host.incoming.listen(
        (data) => received.add(utf8.decode(data)),
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
        onError: (_) {
          if (!closed.isCompleted) closed.complete();
        },
      );

      pair.client.add(utf8.encode('before'));
      await pair.client.flush();
      await _waitUntil(() => received.length == 1);

      pair.client.destroy();

      expect(
        () => pair.client.add(utf8.encode('after')),
        throwsA(isA<SecureChannelException>()),
      );
      await expectLater(
        pair.client.flush(),
        throwsA(isA<SecureChannelException>()),
      );

      await closed.future.timeout(const Duration(seconds: 3));
      expect(received, ['before']);
    });

    test('close is quiet when frames are still queued for decryption', () async {
      final pair = await _openPair(
        identity: identity,
        grants: grants,
        grant: grant,
      );
      final done = Completer<void>();
      final errors = <Object>[];
      pair.host.incoming.listen(
        (_) {},
        onError: (Object error) {
          errors.add(error);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );

      for (var i = 0; i < 25; i++) {
        pair.client.add(utf8.encode('queued-$i'));
      }
      await pair.client.flush();
      // Close while received frames may still be waiting on decryption.
      await pair.host.close();
      await done.future.timeout(const Duration(seconds: 3));
      // Give any in-flight decrypt completions a turn to observe the closed
      // controller; they must return quietly instead of emitting a StateError.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(errors, isEmpty);
    });

    test(
      'default production sequence limit is not weakened for tests',
      () async {
        final pair = await _openPair(
          identity: identity,
          grants: grants,
          grant: grant,
        );
        const count = 200;
        final received = <String>[];
        pair.host.incoming.listen(
          (data) => received.add(utf8.decode(data)),
          onError: (_) {},
        );

        for (var i = 0; i < count; i++) {
          pair.client.add(utf8.encode('m-$i'));
          await pair.client.flush();
        }
        await _waitUntil(() => received.length == count);
        expect(received, hasLength(count));
      },
    );
  });
}
