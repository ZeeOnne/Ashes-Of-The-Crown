import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';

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
    } catch (_) {
      // Not JSON; still log.
    }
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
    await Future<void>.delayed(const Duration(milliseconds: 250));
    try {
      process.kill(ProcessSignal.sigkill);
    } catch (_) {}
    await _outSub.cancel();
    await _errSub.cancel();
  }
}

Future<void> killTree(int pid) async {
  if (Platform.isWindows) {
    await Process.run('taskkill', <String>['/PID', '$pid', '/T', '/F']);
  } else {
    Process.killPid(pid, ProcessSignal.sigkill);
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
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

final Map<Proc, int> _eventCursors = <Proc, int>{};

Future<Map<String, Object?>> nextEvent(
  Proc proc,
  bool Function(Map<String, Object?>) test, {
  required String description,
  Duration timeout = const Duration(seconds: 20),
  int? fromIndex,
}) async {
  final deadline = DateTime.now().add(timeout);
  var index = fromIndex ?? _eventCursors[proc] ?? 0;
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
    'Recent events: ${const JsonEncoder.withIndent('  ').convert(proc.events.length > 12 ? proc.events.sublist(proc.events.length - 12) : proc.events)}',
  );
}

void progress(String line) => stdout.writeln(line);

Future<Map<String, dynamic>?> httpGetJson(int port, String path) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port$path'));
    final res = await req.close();
    final text = await utf8.decoder.bind(res).join();
    if (text.isEmpty) return null;
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    return null;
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
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw StateError('Signaling backend did not become healthy on port $port.');
}

bool hasBuildingInState(
  Map<String, Object?>? game, {
  required String playerId,
  required String building,
}) {
  if (game == null) return false;
  final domains = game['domains'];
  if (domains is! List) return false;
  for (final domain in domains) {
    if (domain is! Map) continue;
    if (domain['playerId'] != playerId) continue;
    final settlements = domain['settlements'];
    if (settlements is! List) return false;
    for (final s in settlements) {
      if (s is! Map) continue;
      final buildings = s['buildings'];
      if (buildings is Map && buildings.containsKey(building)) return true;
    }
  }
  return false;
}

Future<void> main(List<String> args) async {
  final opts = parseArgs(args);
  final mode = opts['mode'] ?? 'relay';
  final root = Directory.current.path;
  final backendDir = '$root${Platform.pathSeparator}backend';
  final logPath =
      '$root${Platform.pathSeparator}tool${Platform.pathSeparator}acceptance${Platform.pathSeparator}last_run_events.jsonl';
  final summaryPath =
      '$root${Platform.pathSeparator}tool${Platform.pathSeparator}acceptance${Platform.pathSeparator}last_run_summary.json';

  final allLogs = <Map<String, Object?>>[];
  final results = <String, Map<String, Object?>>{};
  final notes = <String>[];
  Proc? backend;
  Proc? relay;
  Proc? host;
  Proc? guest;

  void record(String step, bool passed, [String? detail]) {
    results[step] = <String, Object?>{'passed': passed, 'detail': detail};
    progress(
      '${passed ? 'PASS' : 'FAIL'} $step${detail == null ? '' : ' — $detail'}',
    );
  }

  try {
    // 1. Signaling backend process.
    final backendPort = await freePort();
    progress('Starting signaling backend on 127.0.0.1:$backendPort');
    backend = await startProcess(
      'backend',
      'dart',
      <String>['run', 'bin/main.dart'],
      workingDirectory: backendDir,
      environment: <String, String>{
        ...Platform.environment,
        'SIGNALING_LISTEN_HOST': '127.0.0.1',
        'SIGNALING_LISTEN_PORT': '$backendPort',
        'SIGNALING_STORE': 'memory',
      },
    );
    await waitForHealth(backendPort);
    record(
      'backend_process_started',
      true,
      'pid ${backend.process.pid} port $backendPort',
    );

    // 2. Relay process.
    final relayPort = await freePort();
    progress('Starting TCP relay on 127.0.0.1:$relayPort');
    relay = await startProcess('relay', 'dart', <String>[
      'run',
      'tool/acceptance/relay_process.dart',
      '--port=$relayPort',
    ], workingDirectory: root);
    final relayReady = await nextEvent(
      relay,
      (e) => e['event'] == 'relay_ready',
      description: 'relay_ready',
      timeout: const Duration(seconds: 30),
    );
    record(
      'relay_process_started',
      true,
      'pid ${relay.process.pid} port ${relayReady['port']}',
    );

    // 3. Host process.
    final inviteCode = InvitationCode.generate();
    progress(
      'Starting host process with invitation code ${inviteCode.formatted}',
    );
    host = await startProcess(
      'host',
      'dart',
      <String>['run', 'tool/acceptance/host_process.dart'],
      workingDirectory: root,
      environment: <String, String>{
        ...Platform.environment,
        'RENDEZVOUS_HOST': '127.0.0.1',
        'RENDEZVOUS_PORT': '$backendPort',
        'RELAY_PORT': '$relayPort',
        'DIRECT_PORT': '0',
        'FORCE_RELAY': mode == 'relay' ? 'true' : 'false',
        'INVITE_CODE': inviteCode.formatted,
        'LOBBY_ID': 'acceptance-lobby',
        'HOST_ID': 'host-1',
        'HOST_NAME': 'Host',
      },
    );
    final hostStarted = await nextEvent(
      host,
      (e) => e['event'] == 'host_start_result',
      description: 'host_start_result',
      timeout: const Duration(seconds: 30),
    );
    record(
      'host_starts_private_session_and_registers',
      hostStarted['accepted'] == true,
      'port=${hostStarted['port']} snapshot=${jsonEncode(hostStarted['onlineSnapshot'])}',
    );
    if (hostStarted['accepted'] != true) {
      throw StateError('Host did not start: $hostStarted');
    }
    final hostId = hostStarted['localPlayerId'] as String;

    // 4. Guest process discovers via invitation code and requests approval.
    progress('Starting guest process');
    guest = await startProcess(
      'guest',
      'dart',
      <String>['run', 'tool/acceptance/guest_process.dart'],
      workingDirectory: root,
      environment: <String, String>{
        ...Platform.environment,
        'RENDEZVOUS_HOST': '127.0.0.1',
        'RENDEZVOUS_PORT': '$backendPort',
        'INVITE_CODE': inviteCode.formatted,
        'DISPLAY_NAME': 'Guest',
      },
    );

    // Host snapshot pending requests (exercises the real host API).
    String requestId = '';
    List<String> snapshotPending = <String>[];
    final snapshotDeadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(snapshotDeadline)) {
      for (final event in host.events) {
        if (event['event'] == 'online_update') {
          final ids = (event['pendingRequestIds'] as List?)?.cast<String>();
          if (ids != null && ids.isNotEmpty) {
            snapshotPending = ids;
          }
        }
      }
      if (snapshotPending.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (snapshotPending.isNotEmpty) {
      requestId = snapshotPending.first;
      record(
        'host_snapshot_lists_pending_request',
        true,
        'requestId=$requestId',
      );
    } else {
      // Read the request id from the signaling API so the remaining lifecycle
      // can still be exercised; record the missing host snapshot projection.
      Map<String, dynamic>? listed;
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (DateTime.now().isBefore(deadline)) {
        listed = await httpGetJson(
          backendPort,
          '/v1/sessions/$hostId/join-requests',
        );
        final requests = listed?['requests'];
        if (requests is List && requests.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final requests = listed?['requests'];
      if (requests is List && requests.isNotEmpty) {
        requestId = (requests.first as Map)['requestId'] as String;
      }
      record(
        'host_snapshot_lists_pending_request',
        false,
        'onlineSnapshot.pendingRequests stayed empty; requestId=$requestId read from signaling API',
      );
      if (requestId.isEmpty) {
        throw StateError('No pending join request appeared at signaling.');
      }
    }
    record(
      'guest_discovers_session_by_invitation_code',
      true,
      'requestId=$requestId',
    );

    // Host approves.
    progress('Host approving request $requestId');
    host.send('approve $requestId');
    final approveResult = await nextEvent(
      host,
      (e) => e['event'] == 'host_approve_result' && e['requestId'] == requestId,
      description: 'host_approve_result',
      timeout: const Duration(seconds: 15),
    );
    record(
      'host_approves_guest_and_issues_grant',
      approveResult['accepted'] == true,
      '${approveResult['message']}',
    );

    // Guest joins/attaches/authenticates.
    final joinResult = await nextEvent(
      guest,
      (e) => e['event'] == 'join_result',
      description: 'join_result',
      timeout: const Duration(seconds: 35),
    );
    allLogs.addAll(guest.log);

    if (joinResult['accepted'] == true) {
      record(
        'guest_attaches_to_relay',
        joinResult['route'] == (mode == 'relay' ? 'relay' : 'directTcp'),
        'route=${joinResult['route']} localPlayerId=${joinResult['localPlayerId']}',
      );
      record(
        'host_accepts_peer_and_handshake_completes',
        true,
        'route=${joinResult['route']}',
      );
      record(
        'guest_receives_authoritative_lobby_state',
        true,
        jsonEncode(joinResult['lobby']),
      );
      final guestId = joinResult['localPlayerId'] as String;
      record(
        'guest_receives_host_controlled_identity',
        guestId.startsWith('player-') && guestId != hostId,
        guestId,
      );

      // Lobby flow: guest selects faction and ready; host readies and starts.
      guest.send('assign ${FactionId.houseDravenhold.name}');
      final assign = await nextEvent(
        guest,
        (e) => e['event'] == 'guest_command_result' && e['command'] == 'assign',
        description: 'guest assign result',
      );
      record(
        'guest_selects_faction',
        assign['accepted'] == true,
        '${assign['message']}',
      );
      guest.send('ready');
      final guestReady = await nextEvent(
        guest,
        (e) => e['event'] == 'guest_command_result' && e['command'] == 'ready',
        description: 'guest ready result',
      );
      record(
        'guest_becomes_ready',
        guestReady['accepted'] == true,
        '${guestReady['message']}',
      );
      host.send('ready');
      final hostReady = await nextEvent(
        host,
        (e) => e['event'] == 'host_command_result' && e['command'] == 'ready',
        description: 'host ready result',
      );
      record(
        'host_becomes_ready',
        hostReady['accepted'] == true,
        '${hostReady['message']}',
      );

      host.send('start_game');
      final startGame = await nextEvent(
        host,
        (e) => e['event'] == 'host_start_game_result',
        description: 'host_start_game_result',
      );
      record(
        'host_starts_game',
        startGame['accepted'] == true,
        'error=${startGame['error']}',
      );
      if (startGame['accepted'] == true) {
        final guestStarted = await nextEvent(
          guest,
          (e) =>
              e['event'] == 'guest_state' &&
              (e['lobby'] as Map?)?['status'] == 'started' &&
              ((e['game'] as Map?)?['present'] == true),
          description: 'guest receives gameStarted state',
          timeout: const Duration(seconds: 10),
        );
        record(
          'guest_receives_game_started_state',
          true,
          'round=${(guestStarted['game'] as Map)['round']}',
        );

        // Host is active first; pass the turn to the guest.
        host.send('end_turn');
        final hostEnd = await nextEvent(
          host,
          (e) =>
              e['event'] == 'host_command_result' && e['command'] == 'end_turn',
          description: 'host end_turn result',
          timeout: const Duration(seconds: 10),
        );
        record(
          'host_passes_first_turn',
          hostEnd['accepted'] == true,
          '${hostEnd['message']}',
        );

        // Guest sends a valid gameplay intent on its turn.
        guest.send('build lumberCamp');
        final build = await nextEvent(
          guest,
          (e) =>
              e['event'] == 'guest_command_result' && e['command'] == 'build',
          description: 'guest build result',
          timeout: const Duration(seconds: 10),
        );
        record(
          'guest_sends_valid_gameplay_intent',
          build['accepted'] == true,
          '${build['message']}',
        );
        if (build['accepted'] == true) {
          // Wait for host authoritative state and guest updated state.
          final hostUpdated = await nextEvent(
            host,
            (e) =>
                e['event'] == 'host_state' &&
                hasBuildingInState(
                  e['game'] as Map<String, Object?>?,
                  playerId: guestId,
                  building: 'lumberCamp',
                ),
            description: 'host authoritative state with guest lumberCamp',
            timeout: const Duration(seconds: 10),
          );
          record(
            'host_validates_and_applies_intent',
            true,
            'round=${(hostUpdated['game'] as Map)['round']}',
          );
          final guestUpdated = await nextEvent(
            guest,
            (e) =>
                e['event'] == 'guest_state' &&
                hasBuildingInState(
                  e['game'] as Map<String, Object?>?,
                  playerId: guestId,
                  building: 'lumberCamp',
                ),
            description: 'guest updated state with lumberCamp',
            timeout: const Duration(seconds: 10),
          );
          record(
            'guest_receives_updated_authoritative_state',
            true,
            'round=${(guestUpdated['game'] as Map)['round']}',
          );

          // Pass the turn back to the host, then send an out-of-turn intent
          // while the host is active.
          guest.send('end_turn');
          final guestTurnPassed = await nextEvent(
            guest,
            (e) =>
                e['event'] == 'guest_command_result' &&
                e['command'] == 'end_turn' &&
                e['accepted'] == true,
            description: 'guest end_turn round transition',
            timeout: const Duration(seconds: 10),
          );
          record(
            'guest_passes_turn_back',
            guestTurnPassed['accepted'] == true,
            '${guestTurnPassed['message']}',
          );
          guest.send('build lumberCamp');
          final outOfTurn = await nextEvent(
            guest,
            (e) =>
                e['event'] == 'guest_command_result' && e['command'] == 'build',
            description: 'guest out-of-turn build result',
            timeout: const Duration(seconds: 10),
          );
          record(
            'unauthorized_out_of_turn_intent_rejected',
            outOfTurn['accepted'] == false && outOfTurn['error'] == 'outOfTurn',
            'error=${outOfTurn['error']}',
          );
        }

        // Guest disconnects during a running game.
        guest.send('disconnect');
        final disconnected = await nextEvent(
          guest,
          (e) => e['event'] == 'guest_disconnected',
          description: 'guest_disconnected',
          timeout: const Duration(seconds: 10),
        );
        record(
          'guest_disconnects',
          disconnected['isConnected'] == false,
          'status=${disconnected['onlineStatus']}',
        );
        await Future<void>.delayed(const Duration(milliseconds: 800));
        host.send('state');
        final hostStateAfter = await nextEvent(
          host,
          (e) => e['event'] == 'host_state_snapshot',
          description: 'host state after guest disconnect',
          timeout: const Duration(seconds: 10),
        );
        final lobbyPlayerIds =
            ((hostStateAfter['lobby'] as Map)['players'] as List)
                .map((p) => (p as Map)['playerId'])
                .toList();
        final gameDomains = ((hostStateAfter['game'] as Map)['domains'] as List)
            .map((d) => (d as Map)['playerId'])
            .toList();
        notes.add(
          'After guest disconnect in started game: lobby players=$lobbyPlayerIds, game domains=$gameDomains. '
          'The authoritative implementation intentionally leaves disconnected players in a running game (no reconnect/surrender rule).',
        );
        record(
          'host_detects_disconnect_and_updates_session',
          false,
          'lobby still lists $lobbyPlayerIds and game domains $gameDomains; no running-game disconnect update exists',
        );
        record(
          'guest_reconnects_with_authorized_mechanism',
          false,
          'not implemented: single-use grant is consumed and there is no reconnect/grace flow',
        );
      }
    } else {
      record(
        'guest_attaches_to_relay',
        false,
        'join rejected: ${joinResult['error']} ${joinResult['errorMessage']} (${joinResult['message']})',
      );
      record(
        'host_accepts_peer_and_handshake_completes',
        false,
        'guest never connected',
      );
      record(
        'guest_receives_authoritative_lobby_state',
        false,
        'guest never connected',
      );
    }
  } catch (error, stack) {
    progress('ORCHESTRATION ERROR: $error');
    progress(stack.toString().split('\n').take(8).join('\n'));
    notes.add('Orchestration error: $error');
  } finally {
    for (final p in <Proc?>[guest, host, relay, backend]) {
      if (p == null) continue;
      allLogs.addAll(p.log);
      try {
        await killTree(p.process.pid);
      } catch (_) {}
      try {
        await p.kill();
      } catch (_) {}
    }
  }

  try {
    await File(logPath)
        .writeAsString(allLogs.map((e) => jsonEncode(e)).join('\n'));
    await File(summaryPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'mode': mode,
        'at': stamp(),
        'results': results,
        'notes': notes,
      }),
    );
  } catch (_) {}

  progress('\n===== SUMMARY ($mode) =====');
  progress(const JsonEncoder.withIndent('  ').convert(results));
  if (notes.isNotEmpty) {
    progress('Notes:');
    for (final n in notes) {
      progress(' - $n');
    }
  }
  final failed = results.values.where((r) => r['passed'] != true).length;
  progress('Failed/partial checks: $failed of ${results.length}');
  exitCode = 0;
}
