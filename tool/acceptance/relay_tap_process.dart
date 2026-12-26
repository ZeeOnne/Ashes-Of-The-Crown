// Acceptance harness: opaque TCP tap/proxy in front of the real relay process.
//
// It forwards raw bytes between host/guest sockets and the relay upstream
// without parsing or modifying them, and records the forwarded bytes so the
// acceptance audit can verify no plaintext lobby/game payloads appear on the
// relay wire. This is a test/orchestration tool only.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'acceptance_common.dart';

Future<void> main(List<String> args) async {
  final parsed = parseArgs(args);
  final listenPort = int.parse(parsed['port'] ?? '0');
  final upstreamPort = int.parse(parsed['upstream-port'] ?? '');
  final capturePath = parsed['capture'] ?? '';
  if (capturePath.isEmpty) {
    stderr.writeln('Missing --capture=<path>');
    exit(64);
  }

  final capture = File(capturePath).openSync(mode: FileMode.write);
  final server = await ServerSocket.bind(
    InternetAddress.loopbackIPv4,
    listenPort,
  );
  final sockets = <Socket>[];
  final subscriptions = <StreamSubscription<Uint8List>>[];
  var connectionCount = 0;
  var capturedBytes = 0;

  Future<void> handleClient(Socket client) async {
    final id = ++connectionCount;
    Socket upstream;
    try {
      upstream = await Socket.connect(
        InternetAddress.loopbackIPv4,
        upstreamPort,
      );
    } catch (error) {
      emit(<String, Object?>{
        'event': 'tap_connect_failed',
        'id': id,
        'error': '$error',
        'at': stamp(),
      });
      client.destroy();
      return;
    }
    sockets
      ..add(client)
      ..add(upstream);
    emit(<String, Object?>{'event': 'tap_connection', 'id': id, 'at': stamp()});

    void pipe(Socket from, Socket to) {
      final subscription = from.listen(
        (data) {
          capturedBytes += data.length;
          try {
            capture.writeFromSync(data);
          } catch (_) {}
          try {
            to.add(data);
          } catch (_) {
            try {
              to.destroy();
            } catch (_) {}
          }
        },
        onError: (Object _) {
          try {
            to.destroy();
          } catch (_) {}
        },
        onDone: () {
          try {
            to.destroy();
          } catch (_) {}
        },
        cancelOnError: true,
      );
      subscriptions.add(subscription);
    }

    pipe(client, upstream);
    pipe(upstream, client);
  }

  server.listen((client) {
    unawaited(handleClient(client));
  }, onError: (_) {});

  emit(<String, Object?>{
    'event': 'tap_ready',
    'port': server.port,
    'upstreamPort': upstreamPort,
    'capturePath': capturePath,
    'at': stamp(),
  });

  final done = Completer<void>();
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.trim() == 'stop' && !done.isCompleted) done.complete();
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
  await done.future;
  await server.close();
  for (final socket in sockets) {
    try {
      socket.destroy();
    } catch (_) {}
  }
  for (final subscription in subscriptions) {
    try {
      await subscription.cancel();
    } catch (_) {}
  }
  capture.closeSync();
  emit(<String, Object?>{
    'event': 'tap_stopped',
    'connections': connectionCount,
    'bytes': capturedBytes,
    'at': stamp(),
  });
  exit(0);
}
