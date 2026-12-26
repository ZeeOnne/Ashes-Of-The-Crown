// DIAGNOSTIC ONLY - NOT PRODUCTION CODE
// Isolated reproduction of the Windows TCP EOF handshake failure.
// Uses dart:io only. No Flutter, no lobby controllers, no game state.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class DiagEvent {
  DiagEvent({
    required this.role,
    required this.connId,
    required this.event,
    this.detail,
  });
  final String role;
  final int connId;
  final String event;
  final String? detail;
  final DateTime time = DateTime.now();

  String toLine() {
    final ms = time.toUtc().toIso8601String();
    return '[$ms] DIAG role=$role connId=$connId event=$event'
        '${detail == null ? '' : ' detail=$detail'}';
  }
}

void diag(String role, int connId, String event, [String? detail]) {
  print(
    DiagEvent(
      role: role,
      connId: connId,
      event: event,
      detail: detail,
    ).toLine(),
  );
}

Uint8List encodeFrame(List<int> payload) {
  if (payload.length > 64 * 1024) {
    throw StateError('Frame too large');
  }
  final frame = Uint8List(4 + payload.length);
  final data = ByteData.sublistView(frame, 0, 4);
  data.setUint32(0, payload.length, Endian.big);
  frame.setRange(4, frame.length, payload);
  return frame;
}

Map<String, Object?> makeEnvelope({
  required String type,
  required String messageId,
  Map<String, Object?> payload = const <String, Object?>{},
  String? replyTo,
}) {
  final map = <String, Object?>{
    'version': 1,
    'type': type,
    'messageId': messageId,
    'payload': payload,
  };
  if (replyTo != null) map['replyTo'] = replyTo;
  return map;
}

String nextMessageId() =>
    'm-${DateTime.now().microsecondsSinceEpoch}-${DateTime.now().millisecondsSinceEpoch}';

class ServerPeer {
  ServerPeer(this.socket, this.connId, this.acceptedCompleter);
  final Socket socket;
  final int connId;
  final Completer<void> acceptedCompleter;
  final Completer<void> doneCompleter = Completer<void>();
  final List<String> received = <String>[];
  final Completer<void> helloReceived = Completer<void>();
  final Completer<void> welcomeSent = Completer<void>();
  Object? error;
  bool gotDone = false;
  bool gotError = false;
}

class ClientPeer {
  ClientPeer(this.socket, this.connId);
  final Socket socket;
  final int connId;
  final Completer<void> doneCompleter = Completer<void>();
  final List<String> received = <String>[];
  final Completer<void> welcomeReceived = Completer<void>();
  Object? error;
  bool gotDone = false;
  bool gotError = false;
}

Future<Map<String, Object?>> runScenario({
  required bool flushWrites,
  required bool splitWrites,
  required bool clientClosesFirst,
  required Duration closeDelay,
  required int repeatedCycles,
  required bool clientStaysOpen,
}) async {
  final results = <String, Object?>{};
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  diag('server', 0, 'bound', 'port=$port');

  // Pending accept completer: completed when the server accepts a connection.
  Completer<ServerPeer>? pendingAccept;

  final serverSubscription = server.listen((Socket socket) async {
    final connId = identityHashCode(socket);
    final peer = ServerPeer(socket, connId, Completer<void>());
    peer.acceptedCompleter.complete();
    pendingAccept?.complete(peer);
    // Do NOT null out pendingAccept here; the client cycle awaits it after
    // connect() returns. A fresh Completer is created at the start of each cycle.

    diag(
      'server',
      connId,
      'connection_accepted',
      'remote=${socket.remoteAddress.address}:${socket.remotePort}',
    );

    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    socket.listen(
      (Uint8List data) {
        final text = String.fromCharCodes(data);
        peer.received.add(text);
        diag(
          'server',
          connId,
          'data_received',
          'bytes=${data.length} text=$text',
        );
        if (text.contains('"type":"hello"') &&
            !peer.helloReceived.isCompleted) {
          peer.helloReceived.complete();
        }

        if (text.contains('"type":"hello"')) {
          final welcome = makeEnvelope(
            type: 'welcome',
            messageId: nextMessageId(),
            payload: <String, Object?>{'playerId': 'player-1'},
          );
          final lobbyState = makeEnvelope(
            type: 'lobbyState',
            messageId: nextMessageId(),
            payload: <String, Object?>{'playerCount': 2},
          );

          final welcomeBytes = utf8.encode(jsonEncode(welcome));
          final lobbyBytes = utf8.encode(jsonEncode(lobbyState));

          if (splitWrites) {
            socket.add(encodeFrame(welcomeBytes));
            if (flushWrites) socket.flush();
            diag('server', connId, 'send_welcome', 'split flush=$flushWrites');
            Future.delayed(const Duration(milliseconds: 5), () {
              socket.add(encodeFrame(lobbyBytes));
              if (flushWrites) socket.flush();
              diag(
                'server',
                connId,
                'send_lobbyState',
                'split flush=$flushWrites',
              );
              if (!peer.welcomeSent.isCompleted) peer.welcomeSent.complete();
            });
          } else {
            final combined = <int>[];
            combined.addAll(encodeFrame(welcomeBytes));
            combined.addAll(encodeFrame(lobbyBytes));
            socket.add(combined);
            if (flushWrites) socket.flush();
            diag(
              'server',
              connId,
              'send_welcome_lobbyState',
              'combined flush=$flushWrites',
            );
            if (!peer.welcomeSent.isCompleted) peer.welcomeSent.complete();
          }
        }
      },
      onError: (Object error, StackTrace _) {
        peer.error = error;
        peer.gotError = true;
        diag('server', connId, 'on_error', error.toString());
        if (!peer.doneCompleter.isCompleted) peer.doneCompleter.complete();
      },
      onDone: () {
        peer.gotDone = true;
        diag('server', connId, 'onDone');
        if (!peer.doneCompleter.isCompleted) peer.doneCompleter.complete();
      },
      cancelOnError: true,
    );
    diag('server', connId, 'stream_subscription_attached');
  });

  diag('server', 0, 'accept_subscription_attached');

  for (var cycle = 0; cycle < repeatedCycles; cycle++) {
    final cycleId = 'cycle-$cycle';
    diag('client', 0, 'cycle_start', cycleId);

    // Set the accept completer BEFORE connecting so the server's accept
    // callback can complete it even if it fires before connect() returns.
    pendingAccept = Completer<ServerPeer>();

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 4),
    );
    final clientConnId = identityHashCode(client);
    final clientPeer = ClientPeer(client, clientConnId);

    diag('client', clientConnId, 'connected', 'port=$port');

    try {
      client.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    client.listen(
      (Uint8List data) {
        final text = String.fromCharCodes(data);
        clientPeer.received.add(text);
        diag(
          'client',
          clientConnId,
          'data_received',
          'bytes=${data.length} text=$text',
        );
        if (text.contains('"type":"welcome"') &&
            !clientPeer.welcomeReceived.isCompleted) {
          clientPeer.welcomeReceived.complete();
        }
      },
      onError: (Object error, StackTrace _) {
        clientPeer.error = error;
        clientPeer.gotError = true;
        diag('client', clientConnId, 'on_error', error.toString());
        if (!clientPeer.doneCompleter.isCompleted) {
          clientPeer.doneCompleter.complete();
        }
      },
      onDone: () {
        clientPeer.gotDone = true;
        diag('client', clientConnId, 'onDone');
        if (!clientPeer.doneCompleter.isCompleted) {
          clientPeer.doneCompleter.complete();
        }
      },
      cancelOnError: true,
    );
    diag('client', clientConnId, 'stream_subscription_attached');

    // Wait for the server to accept this connection.
    final serverPeer = await pendingAccept.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () =>
          throw TimeoutException('Server did not accept connection.'),
    );

    // Client sends hello handshake.
    final hello = makeEnvelope(
      type: 'hello',
      messageId: nextMessageId(),
      payload: <String, Object?>{'displayName': 'Guest'},
    );
    final helloBytes = utf8.encode(jsonEncode(hello));

    if (splitWrites) {
      final frame = encodeFrame(helloBytes);
      final half = frame.length ~/ 2;
      client.add(frame.sublist(0, half));
      if (flushWrites) client.flush();
      diag(
        'client',
        clientConnId,
        'send_hello',
        'fragmented part1 bytes=$half flush=$flushWrites',
      );
      Future.delayed(const Duration(milliseconds: 5), () {
        client.add(frame.sublist(half));
        if (flushWrites) client.flush();
        diag(
          'client',
          clientConnId,
          'send_hello',
          'fragmented part2 bytes=${frame.length - half} flush=$flushWrites',
        );
      });
    } else {
      client.add(encodeFrame(helloBytes));
      if (flushWrites) client.flush();
      diag('client', clientConnId, 'send_hello', 'combined flush=$flushWrites');
    }

    // Wait for server to receive hello.
    await serverPeer.helloReceived.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        throw TimeoutException('Server did not receive hello in time.');
      },
    );
    diag('client', clientConnId, 'server_received_hello');

    // Wait for client to receive welcome.
    await clientPeer.welcomeReceived.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        throw TimeoutException('Client did not receive welcome in time.');
      },
    );
    diag('client', clientConnId, 'client_received_welcome');

    // Wait for server to have sent welcome.
    await serverPeer.welcomeSent.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        throw TimeoutException('Server did not send welcome in time.');
      },
    );
    diag('server', serverPeer.connId, 'server_sent_welcome');

    // Wait before closing (simulates client continuing to interact).
    await Future<void>.delayed(closeDelay);

    if (!clientStaysOpen) {
      if (clientClosesFirst) {
        diag('client', clientConnId, 'client_initiate_close');
        await client.close();
        diag('client', clientConnId, 'client_closed');
      } else {
        diag('server', serverPeer.connId, 'server_initiate_destroy');
        serverPeer.socket.destroy();
        diag('server', serverPeer.connId, 'server_destroyed');
        diag('client', clientConnId, 'client_close_after_server');
        client.destroy();
        diag('client', clientConnId, 'client_destroyed');
      }
    } else {
      diag('client', clientConnId, 'client_stays_open_no_close');
      diag('server', serverPeer.connId, 'server_stays_open_no_close');
    }

    // Wait for done events.
    String clientDoneResult = 'timeout';
    try {
      await clientPeer.doneCompleter.future.timeout(const Duration(seconds: 3));
      clientDoneResult = 'done';
    } on TimeoutException {
      clientDoneResult = 'timeout';
    } catch (_) {
      clientDoneResult = 'error';
    }

    String serverDoneResult = 'timeout';
    try {
      await serverPeer.doneCompleter.future.timeout(const Duration(seconds: 3));
      serverDoneResult = 'done';
    } on TimeoutException {
      serverDoneResult = 'timeout';
    } catch (_) {
      serverDoneResult = 'error';
    }

    diag('client', clientConnId, 'client_done', 'result=$clientDoneResult');
    diag(
      'server',
      serverPeer.connId,
      'server_done',
      'result=$serverDoneResult',
    );

    results['${cycleId}_client_done'] = clientDoneResult;
    results['${cycleId}_server_done'] = serverDoneResult;
    results['${cycleId}_client_error'] = clientPeer.error?.toString() ?? 'none';
    results['${cycleId}_server_error'] = serverPeer.error?.toString() ?? 'none';
    results['${cycleId}_client_gotDone'] = clientPeer.gotDone;
    results['${cycleId}_server_gotDone'] = serverPeer.gotDone;
    results['${cycleId}_server_received'] = serverPeer.received.join('|');
    results['${cycleId}_client_received'] = clientPeer.received.join('|');

    if (cycle < repeatedCycles - 1) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  await serverSubscription.cancel();
  await server.close();

  return results;
}

Future<void> main() async {
  print('===== TCP EOF Diagnostic Reproduction =====');
  print(
    'Platform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
  );
  print('Dart: ${Platform.version}');
  print('');

  final scenarios = <String, Map<String, Object?>>{};

  // S1: Normal handshake, combined writes, flush, client closes immediately.
  scenarios['S1_normal_combined_flush_client_closes_immediate'] =
      await runScenario(
        flushWrites: true,
        splitWrites: false,
        clientClosesFirst: true,
        closeDelay: Duration.zero,
        repeatedCycles: 1,
        clientStaysOpen: false,
      );

  // S2: Normal handshake, combined writes, NO flush, client closes immediately.
  scenarios['S2_normal_combined_noflush_client_closes_immediate'] =
      await runScenario(
        flushWrites: false,
        splitWrites: false,
        clientClosesFirst: true,
        closeDelay: Duration.zero,
        repeatedCycles: 1,
        clientStaysOpen: false,
      );

  // S3: KEY TEST - client sends hello without flush, then STAYS OPEN.
  // Does the server see spurious onDone even though client never closes?
  scenarios['S3_hello_noflush_client_stays_open_1s'] = await runScenario(
    flushWrites: false,
    splitWrites: false,
    clientClosesFirst: false,
    closeDelay: const Duration(seconds: 1),
    repeatedCycles: 1,
    clientStaysOpen: true,
  );

  // S4: Fragmented hello, no flush, client closes after 1s.
  scenarios['S4_fragmented_hello_noflush_client_closes_1s'] = await runScenario(
    flushWrites: false,
    splitWrites: true,
    clientClosesFirst: true,
    closeDelay: const Duration(seconds: 1),
    repeatedCycles: 1,
    clientStaysOpen: false,
  );

  // S5: Split welcome+lobbyState from server, no flush, client closes after 1s.
  scenarios['S5_split_welcome_noflush_client_closes_1s'] = await runScenario(
    flushWrites: false,
    splitWrites: true,
    clientClosesFirst: true,
    closeDelay: const Duration(seconds: 1),
    repeatedCycles: 1,
    clientStaysOpen: false,
  );

  // S6: Repeated cycles (5x), flush, client closes immediately each time.
  scenarios['S6_repeated_5x_flush_immediate_close'] = await runScenario(
    flushWrites: true,
    splitWrites: false,
    clientClosesFirst: true,
    closeDelay: Duration.zero,
    repeatedCycles: 5,
    clientStaysOpen: false,
  );

  print('');
  print('===== RESULTS SUMMARY =====');
  for (final entry in scenarios.entries) {
    print('${entry.key}:');
    for (final resultEntry in entry.value.entries) {
      print('  ${resultEntry.key}: ${resultEntry.value}');
    }
  }

  print('');
  print('===== DIAGNOSTIC COMPLETE =====');
}
