import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/peer_link.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/relay_client.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/relay_service.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _waitForFirstByte(ByteLink link, String reason) async {
  final completer = Completer<Uint8List>();
  late StreamSubscription<Uint8List> sub;
  sub = link.incoming.listen(
    (chunk) {
      if (!completer.isCompleted) completer.complete(chunk);
    },
    onError: (Object error, StackTrace _) {
      if (!completer.isCompleted) completer.completeError(error);
    },
    cancelOnError: true,
  );
  addTearDown(sub.cancel);
  return completer.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      fail('Timed out waiting for the first byte: $reason');
    },
  );
}

Future<void> _pingPong(ByteLink from, ByteLink to, Uint8List payload) async {
  to.add(payload);
  final received = await _waitForFirstByte(from, 'relay pipe forward');
  expect(received, equals(payload));
}

void main() {
  test(
    'relay pipes bytes host <-> joiner through a loopback pairing',
    () async {
      final service = RelayService(port: 0);
      addTearDown(service.stop);
      await service.start();

      final endpoint = ServiceEndpoint('127.0.0.1', service.port);
      final channelId = RelayChannelGenerator.generateChannelId();
      final joinToken = RelayChannelGenerator.generateJoinToken();

      final host = await RelayConnection.openHost(
        endpoint: endpoint,
        channelId: channelId,
        joinToken: joinToken,
        timeout: const Duration(seconds: 5),
      );
      addTearDown(host.destroy);

      // The joiner must arrive before any reliable data transfer.
      final joiner = await RelayConnection.attachJoiner(
        endpoint: endpoint,
        channelId: channelId,
        joinToken: joinToken,
        timeout: const Duration(seconds: 5),
      );
      addTearDown(joiner.destroy);

      await _pingPong(joiner, host, Uint8List.fromList(<int>[1, 2, 3, 4, 5]));
      await _pingPong(host, joiner, Uint8List.fromList(<int>[9, 8, 7, 6]));
    },
  );

  test('relay rejects an attach with an invalid join token', () async {
    final service = RelayService(port: 0);
    addTearDown(service.stop);
    await service.start();

    final endpoint = ServiceEndpoint('127.0.0.1', service.port);
    final channelId = RelayChannelGenerator.generateChannelId();
    final wrongToken = RelayChannelGenerator.generateJoinToken();

    final host = await RelayConnection.openHost(
      endpoint: endpoint,
      channelId: channelId,
      joinToken: RelayChannelGenerator.generateJoinToken(),
      timeout: const Duration(seconds: 5),
    );
    addTearDown(host.destroy);

    await expectLater(
      RelayConnection.attachJoiner(
        endpoint: endpoint,
        channelId: channelId,
        joinToken: wrongToken,
        timeout: const Duration(seconds: 5),
      ),
      throwsA(isA<SocketException>()),
    );
  });

  test('relay rejects an attach to an unknown channel id', () async {
    final service = RelayService(port: 0);
    addTearDown(service.stop);
    await service.start();

    final endpoint = ServiceEndpoint('127.0.0.1', service.port);
    await expectLater(
      RelayConnection.attachJoiner(
        endpoint: endpoint,
        channelId: RelayChannelGenerator.generateChannelId(),
        joinToken: RelayChannelGenerator.generateJoinToken(),
        timeout: const Duration(seconds: 5),
      ),
      throwsA(isA<SocketException>()),
    );
  });
}
