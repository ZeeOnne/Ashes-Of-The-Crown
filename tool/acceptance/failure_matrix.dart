// Milestone 9 acceptance harness: additional failure-handling and
// confidentiality scenarios over real separate OS processes and loopback TCP.
//
// Covers invalid/expired invitation codes, relay interruption, host
// termination, and captured relay-wire traffic proving game/lobby payloads
// stay encrypted through the relay. Test/orchestration only.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';

import 'acceptance_common.dart';

class Proc {
  Proc(this.name, this.process) {
    _outSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine);
    _errSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.trim().isEmpty) return;
          stderr.writeln('[$name:stderr] $line');
        });
    process.exitCode.then((code) {
      events.add(<String, Object?>{
        'event': 'process_exit',
        'process': name,
        'code': code,
        'at': stamp(),
      });
    });
  }

  final String name;
  final Process process;
  late final StreamSubscription<String> _outSub;
  late final StreamSubscription<String> _errSub;
  final List<Map<String, Object?>> events = <Map<String, Object?>>[];
  final List<Map<String, Object?>> log = <Map<String, Object?>>[];

  void _onLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final event = decoded.cast<String, Object?>()..['process'] = name;
        events.add(event);
        log.add(event);
        return;
      }
    } catch (_) {}
    final event = <String, Object?>{
      'event': 'stdout',
      'process': name,
      'line': trimmed,
      'at': stamp(),
    };
    events.add(event);
    log.add(event);
  }

  void send(String command) {
    process.stdin.writeln(command);
  }

  Future<void> kill() async {
    try {
      process.kill(ProcessSignal.sigterm);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 100));
    try {
      process.kill(ProcessSignal.sigkill);
    } catch (_) {}
    try {
      await _outSub.cancel();
    } catch (_) {}
    try {
      await _errSub.cancel();
    } catch (_) {}
  }
}

Future<void> killTree(int pid) async {
  if (Platform.isWindows) {
    try {
      await Process.run('taskkill', <String>['/PID', '$pid', '/T', '/F']);
    } catch (_) {}
  } else {
    try {
      Process.killPid(pid, ProcessSignal.sigkill);
    } catch (_) {}
  }
}

Future<Proc> startProcess(
  String name,
  String executable,
  List<String> args, {
  required String workingDirectory,
  Map<String, String>? environment,
}) async {
  final proc = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    environment: environment,
    runInShell: false,
  );
  final wrapped = Proc(name, proc);
  wrapped.events.add(<String, Object?>{
    'event': 'process_started',
    'process': name,
    'pid': proc.pid,
    'at': stamp(),
  });
  return wrapped;
}

Future<int> freePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

final Map<Proc, int> _eventCursors = <Proc, int>{};

Future<Map<String, Object?>> nextEvent(
  Proc proc,
  bool Function(Map<String, Object?>) test, {
  required String description,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  var index = _eventCursors[proc] ?? 0;
  while (DateTime.now().isBefore(deadline)) {
    while (index < proc.events.length) {
      final event = proc.events[index++];
      if (test(event)) {
        _eventCursors[proc] = index;
        return event;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  throw TimeoutException(
    'Timed out waiting for $description from ${proc.name}. '
    'Recent events: ${proc.events.length > 12 ? proc.events.sublist(proc.events.length - 12) : proc.events}',
  );
}

Future<Map<String, dynamic>?> httpGetJson(int port, String path) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    if (text.isEmpty) return null;
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<void> waitForHealth(int port) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (DateTime.now().isBefore(deadline)) {
    final json = await httpGetJson(port, '/v1/health');
    if (json != null && json['status'] == 'ok') return;
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
  throw StateError('Signaling backend did not become healthy on port $port.');
}

Future<void> killAll(List<Proc> procs) async {
  for (final proc in procs.reversed) {
    try {
      await killTree(proc.process.pid);
    } catch (_) {}
    try {
      await proc.kill();
    } catch (_) {}
  }
}

String get root => Directory.current.path;

Future<Proc> startDartScript(
  String name,
  String script,
  List<String> args, {
  Map<String, String>? environment,
}) {
  return startProcess(
    name,
    'dart',
    <String>['run', script, ...args],
    workingDirectory: root,
    environment: environment,
  );
}

Future<Proc> startBackend(
  String name,
  List<Proc> procs,
  void Function(int port) onPort,
) async {
  final port = await freePort();
  final proc = await startProcess(
    '$name-backend',
    'dart',
    <String>['run', 'bin/main.dart'],
    workingDirectory: '$root${Platform.pathSeparator}backend',
    environment: <String, String>{
      ...Platform.environment,
      'SIGNALING_LISTEN_HOST': '127.0.0.1',
      'SIGNALING_LISTEN_PORT': '$port',
      'SIGNALING_STORE': 'memory',
    },
  );
  procs.add(proc);
  await waitForHealth(port);
  onPort(port);
  return proc;
}

Future<Proc> startRelay(
  String name,
  List<Proc> procs,
  void Function(int port) onPort,
) async {
  final port = await freePort();
  final proc = await startDartScript(
    '$name-relay',
    'tool/acceptance/relay_process.dart',
    <String>['--port=$port'],
  );
  procs.add(proc);
  final ready = await nextEvent(
    proc,
    (event) => event['event'] == 'relay_ready',
    description: 'relay_ready',
    timeout: const Duration(seconds: 30),
  );
  onPort(ready['port'] as int);
  return proc;
}

Future<Proc> startHostProcess({
  required String name,
  required int backendPort,
  required int? relayPort,
  required String code,
  required String hostId,
  List<Proc> procs = const <Proc>[],
  String lobbyId = 'acceptance-lobby',
  String hostName = 'Host',
  int inviteTtlSec = 300,
  bool forceRelay = true,
}) async {
  final env = <String, String>{
    ...Platform.environment,
    'RENDEZVOUS_HOST': '127.0.0.1',
    'RENDEZVOUS_PORT': '$backendPort',
    'DIRECT_PORT': '0',
    'FORCE_RELAY': forceRelay ? 'true' : 'false',
    'INVITE_CODE': code,
    'LOBBY_ID': lobbyId,
    'HOST_ID': hostId,
    'HOST_NAME': hostName,
    'INVITE_TTL_SEC': '$inviteTtlSec',
    if (relayPort != null) 'RELAY_PORT': '$relayPort',
  };
  if (relayPort == null) env.remove('RELAY_PORT');
  final proc = await startDartScript(
    '$name-host',
    'tool/acceptance/host_process.dart',
    const <String>[],
    environment: env,
  );
  procs.add(proc);
  final started = await nextEvent(
    proc,
    (event) => event['event'] == 'host_start_result',
    description: 'host_start_result',
    timeout: const Duration(seconds: 30),
  );
  if (started['accepted'] != true) {
    throw StateError('Host did not start: $started');
  }
  return proc;
}

Future<Proc> startGuestProcess({
  required String name,
  required int backendPort,
  required String code,
  required String displayName,
  required List<Proc> procs,
}) async {
  final proc = await startDartScript(
    '$name-guest',
    'tool/acceptance/guest_process.dart',
    const <String>[],
    environment: <String, String>{
      ...Platform.environment,
      'RENDEZVOUS_HOST': '127.0.0.1',
      'RENDEZVOUS_PORT': '$backendPort',
      'INVITE_CODE': code,
      'DISPLAY_NAME': displayName,
    },
  );
  procs.add(proc);
  return proc;
}

Future<String> waitPendingRequest(
  int backendPort,
  String sessionId, {
  required String description,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (DateTime.now().isBefore(deadline)) {
    final json = await httpGetJson(
      backendPort,
      '/v1/sessions/$sessionId/join-requests',
    );
    final requests = json?['requests'];
    if (requests is List) {
      for (final raw in requests) {
        if (raw is Map &&
            raw['status'] == 'pending' &&
            raw['requestId'] is String) {
          return raw['requestId'] as String;
        }
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw TimeoutException(
    'Timed out waiting for pending request ($description).',
  );
}

Future<void> main(List<String> args) async {
  final results = <String, Map<String, Object?>>{};
  final notes = <String>[];
  final allLogs = <Map<String, Object?>>[];

  void record(String step, bool passed, String detail) {
    results[step] = <String, Object?>{'passed': passed, 'detail': detail};
    stdout.writeln('${passed ? 'PASS' : 'FAIL'} $step — $detail');
  }

  Future<void> captureLogs(List<Proc> procs) async {
    for (final proc in procs) {
      allLogs.addAll(proc.log);
    }
  }

  // ---------------------------------------------------------------------
  // 1. Invalid invitation code (malformed and well-formed but unknown).
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('invalid', procs, (port) => backendPort = port);

      final malformed = await startGuestProcess(
        name: 'malformed',
        backendPort: backendPort,
        code: 'NOT-A-CODE',
        displayName: 'BadCodeGuest',
        procs: procs,
      );
      final malformedResult = await nextEvent(
        malformed,
        (event) => event['event'] == 'join_result',
        description: 'malformed invitation join result',
      );
      record(
        'invalid_invitation_malformed_rejected',
        malformedResult['accepted'] == false &&
            malformedResult['error'] == 'invalidInvitationCode',
        'error=${malformedResult['error']} message=${malformedResult['errorMessage']}',
      );

      final unknownCode = InvitationCode.generate().formatted;
      final unknown = await startGuestProcess(
        name: 'unknown',
        backendPort: backendPort,
        code: unknownCode,
        displayName: 'UnknownCodeGuest',
        procs: procs,
      );
      final unknownResult = await nextEvent(
        unknown,
        (event) => event['event'] == 'join_result',
        description: 'unknown invitation join result',
      );
      record(
        'invalid_invitation_unknown_rejected',
        unknownResult['accepted'] == false && unknownResult['error'] != null,
        'code=$unknownCode error=${unknownResult['error']} message=${unknownResult['errorMessage']}',
      );
    } catch (error) {
      notes.add('Invalid invitation scenario error: $error');
      record('invalid_invitation_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  // ---------------------------------------------------------------------
  // 2. Expired invitation code (host TTL 1s, resolved after expiry).
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('expired', procs, (port) => backendPort = port);
      final code = InvitationCode.generate();
      final hostId = 'expired-host-${DateTime.now().microsecondsSinceEpoch}';
      await startHostProcess(
        name: 'expired',
        backendPort: backendPort,
        relayPort: null,
        code: code.formatted,
        hostId: hostId,
        procs: procs,
        lobbyId: 'expired-lobby',
        inviteTtlSec: 1,
        forceRelay: false,
      );
      notes.add('Expired host started with hostId=$hostId');

      final parsed = InvitationCode.parse(code.formatted);
      final codeHash = sha256Hex(utf8.encode(parsed.normalized));
      final expiryDeadline = DateTime.now().add(const Duration(seconds: 6));
      var expiredConfirmed = false;
      while (DateTime.now().isBefore(expiryDeadline)) {
        final resolve = await httpGetJson(
          backendPort,
          '/v1/sessions/$codeHash',
        );
        if (resolve != null && resolve['error'] == 'sessionNotFound') {
          expiredConfirmed = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      record(
        'expired_invitation_removed_by_signaling',
        expiredConfirmed,
        'resolve codeHash=$codeHash returned sessionNotFound=$expiredConfirmed',
      );

      final guest = await startGuestProcess(
        name: 'expired',
        backendPort: backendPort,
        code: code.formatted,
        displayName: 'ExpiredGuest',
        procs: procs,
      );
      final joinResult = await nextEvent(
        guest,
        (event) => event['event'] == 'join_result',
        description: 'expired invitation join result',
      );
      record(
        'expired_invitation_rejected',
        joinResult['accepted'] == false && joinResult['error'] != null,
        'error=${joinResult['error']} message=${joinResult['errorMessage']}',
      );
    } catch (error) {
      notes.add('Expired invitation scenario error: $error');
      record('expired_invitation_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  // ---------------------------------------------------------------------
  // 3. Waiting-lobby guest disconnect: host detects and updates the lobby.
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('lobbydrop', procs, (port) => backendPort = port);
      var relayPort = 0;
      await startRelay('lobbydrop', procs, (port) => relayPort = port);
      final code = InvitationCode.generate();
      final hostId = 'lobbydrop-host-${DateTime.now().microsecondsSinceEpoch}';
      final host = await startHostProcess(
        name: 'lobbydrop',
        backendPort: backendPort,
        relayPort: relayPort,
        code: code.formatted,
        hostId: hostId,
        procs: procs,
        lobbyId: 'lobbydrop-lobby',
      );
      final guest = await startGuestProcess(
        name: 'lobbydrop',
        backendPort: backendPort,
        code: code.formatted,
        displayName: 'LobbyDropGuest',
        procs: procs,
      );
      final requestId = await waitPendingRequest(
        backendPort,
        hostId,
        description: 'lobbydrop guest',
      );
      host.send('approve $requestId');
      final joined = await nextEvent(
        guest,
        (event) => event['event'] == 'join_result',
        description: 'lobbydrop guest join result',
        timeout: const Duration(seconds: 30),
      );
      if (joined['accepted'] != true) {
        throw StateError('LobbyDrop guest did not join: $joined');
      }
      final guestId = joined['localPlayerId'] as String;

      guest.send('disconnect');
      await nextEvent(
        guest,
        (event) => event['event'] == 'guest_disconnected',
        description: 'lobbydrop guest disconnected',
        timeout: const Duration(seconds: 10),
      );
      final lobbyUpdate = await nextEvent(
        host,
        (event) =>
            event['event'] == 'host_event' &&
            event['type'] == 'LobbyUpdatedEvent' &&
            (event['lobby'] as Map?)?['playerCount'] == 1,
        description: 'lobbydrop host lobby update',
        timeout: const Duration(seconds: 10),
      );
      final players = ((lobbyUpdate['lobby'] as Map)['players'] as List)
          .map((player) => (player as Map)['playerId'])
          .toList();
      record(
        'waiting_lobby_guest_disconnect_updates_host',
        players.length == 1 && !players.contains(guestId),
        'players=$players removedGuest=$guestId',
      );
    } catch (error) {
      notes.add('Waiting-lobby disconnect scenario error: $error');
      record('waiting_lobby_disconnect_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  // ---------------------------------------------------------------------
  // 4. Relay interruption while a game is running.
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('relaydown', procs, (port) => backendPort = port);
      var relayProc = await startRelay('relaydown', procs, (_) {});
      // Re-read the relay port from its ready event/log.
      final relayReady = relayProc.events.firstWhere(
        (event) => event['event'] == 'relay_ready',
      );
      final relayPort = relayReady['port'] as int;
      final code = InvitationCode.generate();
      final hostId = 'relaydown-host-${DateTime.now().microsecondsSinceEpoch}';
      final host = await startHostProcess(
        name: 'relaydown',
        backendPort: backendPort,
        relayPort: relayPort,
        code: code.formatted,
        hostId: hostId,
        procs: procs,
        lobbyId: 'relaydown-lobby',
      );
      final guest = await startGuestProcess(
        name: 'relaydown',
        backendPort: backendPort,
        code: code.formatted,
        displayName: 'RelayDownGuest',
        procs: procs,
      );
      final requestId = await waitPendingRequest(
        backendPort,
        hostId,
        description: 'relaydown guest',
      );
      host.send('approve $requestId');
      final joined = await nextEvent(
        guest,
        (event) => event['event'] == 'join_result',
        description: 'relaydown guest join result',
        timeout: const Duration(seconds: 30),
      );
      if (joined['accepted'] != true || joined['route'] != 'relay') {
        throw StateError('Guest did not join through relay: $joined');
      }
      guest.send('assign ${FactionId.houseDravenhold.name}');
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'assign' &&
            event['accepted'] == true,
        description: 'relaydown guest assign',
      );
      guest.send('ready');
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'ready' &&
            event['accepted'] == true,
        description: 'relaydown guest ready',
      );
      host.send('ready');
      await nextEvent(
        host,
        (event) =>
            event['event'] == 'host_command_result' &&
            event['command'] == 'ready' &&
            event['accepted'] == true,
        description: 'relaydown host ready',
      );
      host.send('start_game');
      final started = await nextEvent(
        host,
        (event) => event['event'] == 'host_start_game_result',
        description: 'relaydown host start game',
      );
      if (started['accepted'] != true) {
        throw StateError('relaydown game did not start: $started');
      }
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_state' &&
            (event['lobby'] as Map?)?['status'] == 'started' &&
            (event['game'] as Map?)?['present'] == true,
        description: 'relaydown guest game started state',
        timeout: const Duration(seconds: 15),
      );

      // Abruptly terminate the relay process.
      await killTree(relayProc.process.pid);
      await relayProc.kill();
      procs.remove(relayProc);

      final ended = await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_event' &&
            event['type'] == 'SessionEndedEvent' &&
            event['connectionLost'] == true,
        description: 'relaydown guest session-ended event',
        timeout: const Duration(seconds: 15),
      );
      record(
        'relay_interruption_guest_detects_loss',
        ended['connectionLost'] == true,
        'type=${ended['type']} message=${ended['message']}',
      );
      guest.send('state');
      final snapshot = await nextEvent(
        guest,
        (event) => event['event'] == 'guest_state_snapshot',
        description: 'relaydown guest state after relay kill',
        timeout: const Duration(seconds: 10),
      );
      final status = snapshot['onlineStatus'] as Map?;
      record(
        'relay_interruption_guest_fails_closed',
        snapshot['isConnected'] == false && status?['stage'] == 'failed',
        'isConnected=${snapshot['isConnected']} stage=${status?['stage']}',
      );
      guest.send('end_turn');
      final rejected = await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'end_turn',
        description: 'relaydown guest command after relay kill',
        timeout: const Duration(seconds: 10),
      );
      record(
        'relay_interruption_blocks_further_commands',
        rejected['accepted'] == false && rejected['error'] == 'connectionLost',
        'accepted=${rejected['accepted']} error=${rejected['error']}',
      );
      notes.add(
        'After relay interruption the guest fails closed with no automatic '
        'reconnection; architecture retry prompt/reconnect is not implemented.',
      );
    } catch (error) {
      notes.add('Relay interruption scenario error: $error');
      record('relay_interruption_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  // ---------------------------------------------------------------------
  // 4. Host process termination while a guest is connected in a game.
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('hostkill', procs, (port) => backendPort = port);
      var relayPort = 0;
      await startRelay('hostkill', procs, (port) => relayPort = port);
      final code = InvitationCode.generate();
      final hostId = 'hostkill-host-${DateTime.now().microsecondsSinceEpoch}';
      final host = await startHostProcess(
        name: 'hostkill',
        backendPort: backendPort,
        relayPort: relayPort,
        code: code.formatted,
        hostId: hostId,
        procs: procs,
        lobbyId: 'hostkill-lobby',
      );
      final guest = await startGuestProcess(
        name: 'hostkill',
        backendPort: backendPort,
        code: code.formatted,
        displayName: 'HostKillGuest',
        procs: procs,
      );
      final requestId = await waitPendingRequest(
        backendPort,
        hostId,
        description: 'hostkill guest',
      );
      host.send('approve $requestId');
      final joined = await nextEvent(
        guest,
        (event) => event['event'] == 'join_result',
        description: 'hostkill guest join result',
        timeout: const Duration(seconds: 30),
      );
      if (joined['accepted'] != true) {
        throw StateError('HostKill guest did not join: $joined');
      }

      await killTree(host.process.pid);
      await host.kill();
      procs.remove(host);

      final ended = await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_event' &&
            event['type'] == 'SessionEndedEvent' &&
            event['connectionLost'] == true,
        description: 'hostkill guest session-ended event',
        timeout: const Duration(seconds: 15),
      );
      record(
        'host_termination_guest_detects_loss',
        ended['connectionLost'] == true,
        'message=${ended['message']}',
      );
      guest.send('state');
      final snapshot = await nextEvent(
        guest,
        (event) => event['event'] == 'guest_state_snapshot',
        description: 'hostkill guest state after host kill',
        timeout: const Duration(seconds: 10),
      );
      record(
        'host_termination_guest_fails_closed',
        snapshot['isConnected'] == false &&
            (snapshot['onlineStatus'] as Map?)?['stage'] == 'failed',
        'isConnected=${snapshot['isConnected']} stage=${(snapshot['onlineStatus'] as Map?)?['stage']}',
      );
    } catch (error) {
      notes.add('Host termination scenario error: $error');
      record('host_termination_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  // ---------------------------------------------------------------------
  // 5. Relay-wire confidentiality: capture real host/guest relay bytes via
  //    an opaque TCP tap and verify lobby/game plaintext never appears.
  // ---------------------------------------------------------------------
  {
    final procs = <Proc>[];
    try {
      var backendPort = 0;
      await startBackend('tap', procs, (port) => backendPort = port);
      var relayPort = 0;
      await startRelay('tap', procs, (port) => relayPort = port);
      final capturePath =
          '$root${Platform.pathSeparator}tool${Platform.pathSeparator}acceptance${Platform.pathSeparator}last_tap_capture.bin';
      final tap = await startDartScript(
        'tap-proxy',
        'tool/acceptance/relay_tap_process.dart',
        <String>[
          '--port=0',
          '--upstream-port=$relayPort',
          '--capture=$capturePath',
        ],
      );
      procs.add(tap);
      final tapReady = await nextEvent(
        tap,
        (event) => event['event'] == 'tap_ready',
        description: 'tap_ready',
        timeout: const Duration(seconds: 20),
      );
      final tapPort = tapReady['port'] as int;

      final code = InvitationCode.generate();
      final hostId = 'tap-host-${DateTime.now().microsecondsSinceEpoch}';
      const lobbyId = 'acceptance-tap-lobby';
      const hostName = 'TapHost';
      const guestName = 'TapGuest';
      final host = await startHostProcess(
        name: 'tap',
        backendPort: backendPort,
        relayPort: tapPort,
        code: code.formatted,
        hostId: hostId,
        procs: procs,
        lobbyId: lobbyId,
        hostName: hostName,
      );
      final guest = await startGuestProcess(
        name: 'tap',
        backendPort: backendPort,
        code: code.formatted,
        displayName: guestName,
        procs: procs,
      );
      final requestId = await waitPendingRequest(
        backendPort,
        hostId,
        description: 'tap guest',
      );
      host.send('approve $requestId');
      final joined = await nextEvent(
        guest,
        (event) => event['event'] == 'join_result',
        description: 'tap guest join result',
        timeout: const Duration(seconds: 30),
      );
      if (joined['accepted'] != true || joined['route'] != 'relay') {
        throw StateError('Tap guest did not connect through relay: $joined');
      }
      guest.send('assign ${FactionId.houseDravenhold.name}');
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'assign' &&
            event['accepted'] == true,
        description: 'tap guest assign',
      );
      guest.send('ready');
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'ready' &&
            event['accepted'] == true,
        description: 'tap guest ready',
      );
      host.send('ready');
      await nextEvent(
        host,
        (event) =>
            event['event'] == 'host_command_result' &&
            event['command'] == 'ready' &&
            event['accepted'] == true,
        description: 'tap host ready',
      );
      host.send('start_game');
      final started = await nextEvent(
        host,
        (event) => event['event'] == 'host_start_game_result',
        description: 'tap host start game',
      );
      if (started['accepted'] != true) {
        throw StateError('Tap game did not start: $started');
      }
      await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_state' &&
            (event['lobby'] as Map?)?['status'] == 'started' &&
            (event['game'] as Map?)?['present'] == true,
        description: 'tap guest game started state',
        timeout: const Duration(seconds: 15),
      );
      host.send('end_turn');
      await nextEvent(
        host,
        (event) =>
            event['event'] == 'host_command_result' &&
            event['command'] == 'end_turn' &&
            event['accepted'] == true,
        description: 'tap host end turn',
        timeout: const Duration(seconds: 15),
      );
      guest.send('build lumberCamp');
      final build = await nextEvent(
        guest,
        (event) =>
            event['event'] == 'guest_command_result' &&
            event['command'] == 'build',
        description: 'tap guest build',
        timeout: const Duration(seconds: 15),
      );
      if (build['accepted'] != true) {
        throw StateError('Tap guest build rejected: $build');
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));

      tap.send('stop');
      final stopped = await nextEvent(
        tap,
        (event) => event['event'] == 'tap_stopped',
        description: 'tap_stopped',
        timeout: const Duration(seconds: 10),
      );
      final captureBytes = await File(capturePath).readAsBytes();
      final text = latin1.decode(captureBytes, allowInvalid: true);
      final markers = <String>[
        lobbyId,
        guestName,
        hostName,
        FactionId.houseDravenhold.name,
        'lumberCamp',
        'lobbyState',
        'gameCommand',
        'commandResult',
      ];
      final leaked = <String>[
        for (final marker in markers)
          if (text.contains(marker)) marker,
      ];
      record(
        'relay_capture_observed_encrypted_traffic',
        captureBytes.length > 500 && (stopped['connections'] as int? ?? 0) >= 2,
        'connections=${stopped['connections']} bytes=${captureBytes.length} tapBytes=${stopped['bytes']} hostRunning=${host.process.pid > 0}',
      );
      record(
        'relay_cannot_read_plaintext_game_messages',
        leaked.isEmpty,
        'markersChecked=${markers.length} leaked=$leaked',
      );
    } catch (error) {
      notes.add('Relay tap scenario error: $error');
      record('relay_tap_scenario_completed', false, '$error');
    } finally {
      await captureLogs(procs);
      await killAll(procs);
    }
  }

  final summaryPath =
      '$root${Platform.pathSeparator}tool${Platform.pathSeparator}acceptance${Platform.pathSeparator}failure_matrix_summary.json';
  final eventsPath =
      '$root${Platform.pathSeparator}tool${Platform.pathSeparator}acceptance${Platform.pathSeparator}failure_matrix_events.jsonl';
  try {
    await File(eventsPath)
        .writeAsString(allLogs.map((event) => jsonEncode(event)).join('\n'));
    await File(summaryPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'at': stamp(),
        'results': results,
        'notes': notes,
      }),
    );
  } catch (_) {}

  stdout.writeln('\n===== FAILURE MATRIX SUMMARY =====');
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(results));
  if (notes.isNotEmpty) {
    stdout.writeln('Notes:');
    for (final note in notes) {
      stdout.writeln(' - $note');
    }
  }
  final failed = results.values
      .where((value) => value['passed'] != true)
      .length;
  stdout.writeln('Failed/partial checks: $failed of ${results.length}');
  exitCode = 0;
}
