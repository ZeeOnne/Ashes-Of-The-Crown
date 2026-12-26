import 'dart:async';
import 'dart:convert';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/rendezvous_service.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/secure_channel.dart';
import 'package:flutter_test/flutter_test.dart';

HostRegistration _registration(
  String sessionId,
  InvitationCode code,
  String hostIdentityPublicKey,
) {
  return HostRegistration(
    sessionId: sessionId,
    invitationCode: code,
    invitationTtl: const Duration(minutes: 5),
    maxPlayers: 4,
    currentPlayers: 1,
    hostIdentityPublicKey: hostIdentityPublicKey,
    directEndpoints: const <DirectEndpoint>[DirectEndpoint('127.0.0.1', 50001)],
    relay: null,
  );
}

Future<RendezvousService> _startService() async {
  final service = RendezvousService(port: 0);
  addTearDown(service.stop);
  await service.start();
  expect(service.isRunning, isTrue);
  return service;
}

void main() {
  test(
    'host registers, joiner requests, host approves, joiner receives the grant',
    () async {
      final service = await _startService();
      final endpoint = ServiceEndpoint('127.0.0.1', service.port);
      final factory = LocalRendezvousClientFactory(endpoint);

      final hostIdentity = await HostIdentity.generate();
      final hostChannel = factory.createHostChannel(endpoint);
      addTearDown(hostChannel.close);
      final code = InvitationCode.generate();
      final registered = await hostChannel.register(
        _registration('host-1', code, hostIdentity.publicKeyBase64),
      );
      expect(
        registered.accepted,
        isTrue,
        reason: registered.error?.message ?? registered.message,
      );

      final joinRequest = Completer<RendezvousJoinRequestedEvent>();
      final sub = hostChannel.events.listen((event) {
        if (event is RendezvousJoinRequestedEvent && !joinRequest.isCompleted) {
          joinRequest.complete(event);
        }
      });
      addTearDown(sub.cancel);

      final joinerChannel = factory.createJoinChannel(endpoint);
      addTearDown(joinerChannel.close);
      final pending = joinerChannel.requestJoin(
        code: code.toString(),
        displayName: 'Guest',
      );

      final request = await joinRequest.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () =>
            fail('Timed out waiting for the host to see the join request.'),
      );
      expect(request.request.displayName, 'Guest');

      final joinSecret = base64UrlEncode(secureRandomBytes(32));
      final approval = await hostChannel.approve(
        request.request.requestId,
        ApprovalGrant(
          requestId: request.request.requestId,
          joinSecret: joinSecret,
        ),
      );
      expect(
        approval.accepted,
        isTrue,
        reason: approval.error?.message ?? approval.message,
      );

      final decision = await pending.timeout(
        const Duration(seconds: 5),
        onTimeout: () =>
            fail('Timed out waiting for the joiner to be approved.'),
      );
      expect(decision.approved, isTrue);
      expect(decision.joinSecret, joinSecret);
      expect(decision.sessionId, 'host-1');
      expect(decision.hostIdentityPublicKey, hostIdentity.publicKeyBase64);
    },
  );

  test(
    'host rejects a pending request and the joiner sees the refusal',
    () async {
      final service = await _startService();
      final endpoint = ServiceEndpoint('127.0.0.1', service.port);
      final factory = LocalRendezvousClientFactory(endpoint);

      final hostIdentity = await HostIdentity.generate();
      final hostChannel = factory.createHostChannel(endpoint);
      addTearDown(hostChannel.close);
      final code = InvitationCode.generate();
      final registered = await hostChannel.register(
        _registration('host-3', code, hostIdentity.publicKeyBase64),
      );
      expect(registered.accepted, isTrue);

      final joinRequest = Completer<RendezvousJoinRequestedEvent>();
      final sub = hostChannel.events.listen((event) {
        if (event is RendezvousJoinRequestedEvent && !joinRequest.isCompleted) {
          joinRequest.complete(event);
        }
      });
      addTearDown(sub.cancel);

      final joinerChannel = factory.createJoinChannel(endpoint);
      addTearDown(joinerChannel.close);
      final pending = joinerChannel.requestJoin(
        code: code.toString(),
        displayName: 'Guest',
      );

      final request = await joinRequest.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => fail('Timed out waiting for the join request.'),
      );

      final rejection = await hostChannel.reject(request.request.requestId);
      expect(
        rejection.accepted,
        isTrue,
        reason: rejection.error?.message ?? rejection.message,
      );

      final decision = await pending.timeout(
        const Duration(seconds: 5),
        onTimeout: () =>
            fail('Timed out waiting for the joiner to be rejected.'),
      );
      expect(decision.approved, isFalse);
      expect(decision.error, isNotNull);
    },
  );
}
