// Milestone 9 acceptance driver: runs the real backend, relay, host, and guest
// as separate OS processes and exercises the online lifecycle and protocol
// security cases. This is a test/orchestration tool, not production code.
//
// Usage:
//   dart run tool/acceptance/acceptance_driver.dart lifecycle
//   dart run tool/acceptance/acceptance_driver.dart security
//   dart run tool/acceptance/acceptance_driver.dart all

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/multiplayer/invitation_code.dart';

import 'acceptance_util.dart';

Future<void> main(List<String> args) async {
  final args_ = parseArgs(args);
  final mode = args_['mode'] ?? 'all';
  try {
    if (mode == 'lifecycle' || mode == 'all') {
      final run = _AcceptanceRun();
      try {
        await _runLifecycle(run);
      } finally {
        await run.stop();
      }
    }
    if (mode == 'security' || mode == 'all') {
      final run = _AcceptanceRun();
      try {
        await _runSecurity(run);
      } finally {
        await run.stop();
      }
    }
    printJson('acceptance-summary', <String, Object?>{
      'mode': mode,
      'passed': true,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  } catch (error, stackTrace) {
    printJson('acceptance-failed', <String, Object?>{
      'message': '$error',
      'stackTrace': stackTrace.toString(),
    });
    exitCode = 1;
  }
}

Future<void> _runLifecycle(_AcceptanceRun run) async {
  await run.start();
  final guestName = 'guest-${DateTime.now().microsecondsSinceEpoch}';

  final guest = await run.startGuest(guestName, 'full');
  final pending = await run.waitPendingNamed(
    guestName,
    const Duration(seconds: 20),
  );
  await run.hostProcess.sendLine('approve ${pending['requestId']}');

  Map<String, Object?> joined;
  try {
    joined = await guest.waitForEvent('joined', const Duration(seconds: 20));
  } catch (error) {
    printJson('debug-lifecycle-failure', <String, Object?>{
      'host': run.host?.output,
      'backend': run.backend?.output,
      'relay': run.relay?.output,
      'guest': guest.output,
    });
    rethrow;
  }
  if (joined['route'] != 'relay') {
    throw StateError(
      'Expected the guest to use the relay, got ${joined['route']}.',
    );
  }

  await guest.waitForEvent('guest-ready', const Duration(seconds: 20));
  await run.hostProcess.sendLine('host-ready');
  await run.hostProcess.waitForEvent(
    'command-result',
    const Duration(seconds: 10),
    where: (event) =>
        event['command'] == 'host-ready' && event['accepted'] == true,
  );

  await run.hostProcess.sendLine('start');
  await run.hostProcess.waitForEvent(
    'command-result',
    const Duration(seconds: 10),
    where: (event) => event['command'] == 'start' && event['accepted'] == true,
  );

  await guest.waitForEvent('game-started', const Duration(seconds: 20));
  await run.hostProcess.sendLine('end-turn');
  await run.hostProcess.waitForEvent(
    'command-result',
    const Duration(seconds: 10),
    where: (event) =>
        event['command'] == 'end-turn' && event['accepted'] == true,
  );
  final build = await guest.waitForEvent(
    'build-result',
    const Duration(seconds: 20),
  );
  if (build['accepted'] != true) {
    throw StateError('Guest lumberCamp build was rejected: $build');
  }
  final endTurn = await guest.waitForEvent(
    'end-turn-result',
    const Duration(seconds: 20),
  );
  if (endTurn['accepted'] != true) {
    throw StateError('Guest endTurn was rejected: $endTurn');
  }
  await guest.waitForEvent('turn-passed', const Duration(seconds: 20));

  await run.hostProcess.sendLine('state');
  final hostState = await run.hostProcess.waitForEvent(
    'host-state',
    const Duration(seconds: 10),
  );
  if (hostState['game'] == null) {
    throw StateError('Host game state was not reported after the guest turn.');
  }

  await guest.sendLine('quit');
  await guest.waitForEvent('guest-disconnected', const Duration(seconds: 10));
  await run.hostProcess.sendLine('stop');
  await run.hostProcess.waitForEvent(
    'host-stopped',
    const Duration(seconds: 10),
  );

  printJson('lifecycle-passed', <String, Object?>{
    'route': joined['route'],
    'hostSessionId': run.hostSessionId,
    'guestPlayerId': joined['playerId'],
    'guestLobbyId': joined['lobbyId'],
  });
}

Future<void> _runSecurity(_AcceptanceRun run) async {
  await run.start();

  final probe = await run.startDart(
    'tool/acceptance/acceptance_relay_probe.dart',
    <String>['--port=${run.relayPort}'],
  );
  final probeResult = await probe.waitForEvent(
    'relay-probe',
    const Duration(seconds: 20),
  );
  if (probeResult['passed'] != true) {
    throw StateError('Relay probe failed: $probeResult');
  }
  await probe.waitForExit(const Duration(seconds: 5));

  final cases = <_SecurityCase>[
    _SecurityCase('unauthorized', 'unauthorized-results', (event) {
      if (event['allHostOnlyOrSpoofRejected'] != true) {
        throw StateError(
          'Unauthorized host-only/spoofed intent was accepted: $event',
        );
      }
      if (event['connectionUsable'] != true) {
        throw StateError(
          'Connection was unusable after rejected intents: $event',
        );
      }
    }),
    _SecurityCase('malformed', 'malformed-result', (event) {
      if (event['rejected'] != true) {
        throw StateError('Malformed frame was accepted: $event');
      }
    }),
    _SecurityCase('oversized', 'oversized-result', (event) {
      if (event['rejected'] != true) {
        throw StateError('Oversized frame was accepted: $event');
      }
    }),
    _SecurityCase('replay', 'replay-result', (event) {
      if (event['rejected'] != true) {
        throw StateError('Replayed grant was accepted: $event');
      }
    }),
    _SecurityCase('fingerprint', 'fingerprint-result', (event) {
      if (event['rejected'] != true) {
        throw StateError('Mismatched host fingerprint was accepted: $event');
      }
    }),
  ];

  for (final testCase in cases) {
    final name =
        'raw-${testCase.name}-${DateTime.now().microsecondsSinceEpoch}';
    final raw = await run.startRaw(
      mode: testCase.name,
      name: name,
      wrongFingerprint: testCase.name == 'fingerprint',
    );
    final pending = await run.waitPendingNamed(
      name,
      const Duration(seconds: 20),
    );
    await run.hostProcess.sendLine('approve ${pending['requestId']}');
    final event = await raw.waitForEvent(
      testCase.eventType,
      const Duration(seconds: 20),
    );
    testCase.check(event);
    await raw.waitForExit(const Duration(seconds: 5));
  }

  printJson('security-passed', <String, Object?>{
    'cases': cases.map((testCase) => testCase.name).toList(),
    'relayProbe': 'passed',
  });
}

class _SecurityCase {
  _SecurityCase(this.name, this.eventType, this.check);

  final String name;
  final String eventType;
  final void Function(Map<String, Object?> event) check;
}

class _AcceptanceRun {
  ManagedProcess? backend;
  ManagedProcess? relay;
  ManagedProcess? host;
  Uri? backendBase;
  int relayPort = 0;
  int hostPort = 0;
  String hostSessionId = '';
  String code = '';

  ManagedProcess get hostProcess => host!;

  Future<ManagedProcess> startDart(
    String script,
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) {
    return _startDart(
      script,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
    );
  }

  Future<void> start() async {
    code = InvitationCode.generate().toString();
    final backendPort = await freePort();
    backendBase = Uri.parse('http://127.0.0.1:$backendPort');
    backend = await ManagedProcess.start(
      <String>['run', 'bin/main.dart'],
      workingDirectory: '$root/backend',
      environment: <String, String>{
        ...Platform.environment,
        'SIGNALING_LISTEN_HOST': '127.0.0.1',
        'SIGNALING_LISTEN_PORT': '$backendPort',
        'SIGNALING_STORE': 'memory',
      },
    );
    await _waitBackend();

    relayPort = await freePort();
    relay = await _startDart('tool/acceptance/relay_entrypoint.dart', <String>[
      '--port=$relayPort',
    ]);
    await relay!.waitForEvent('relay-ready', const Duration(seconds: 10));

    hostSessionId = 'host-${DateTime.now().microsecondsSinceEpoch}';
    host = await _startDart('tool/acceptance/acceptance_host.dart', <String>[
      '--rendezvous=$backendBase',
      '--code=$code',
      '--session-id=$hostSessionId',
      '--direct-port=0',
      '--relay=http://127.0.0.1:$relayPort',
      '--bogus-direct=127.0.0.1:1',
      '--ttl-ms=600000',
    ]);
    final ready = await host!.waitForEvent(
      'host-ready',
      const Duration(seconds: 20),
    );
    if (ready['sessionId'] != hostSessionId) {
      throw StateError('Host session id mismatch: $ready');
    }
    hostPort = ready['directPort'] as int;
    printJson('debug-host-ready', <String, Object?>{
      'sessionId': ready['sessionId'],
      'directPort': ready['directPort'],
      'relay': ready['relay'],
      'advertised': ready['advertised'],
    });
  }

  Future<void> _waitBackend() async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final response = await httpJson(
          'GET',
          backendBase!.replace(path: '/v1/health'),
        );
        if (response['status'] == 'ok') return;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError(
      'Signaling backend did not become healthy.\n${backend?.output}',
    );
  }

  Future<ManagedProcess> startGuest(String name, String scenario) {
    return _startDart('tool/acceptance/acceptance_guest.dart', <String>[
      '--rendezvous=$backendBase',
      '--code=$code',
      '--name=$name',
      '--scenario=$scenario',
      '--direct-timeout-ms=200',
    ]);
  }

  Future<ManagedProcess> startRaw({
    required String mode,
    required String name,
    bool wrongFingerprint = false,
  }) {
    final args = <String>[
      '--rendezvous=$backendBase',
      '--code=$code',
      '--name=$name',
      '--mode=$mode',
      '--host-port=$hostPort',
    ];
    if (wrongFingerprint) args.add('--wrong-fingerprint=true');
    return _startDart('tool/acceptance/acceptance_raw_client.dart', args);
  }

  Future<Map<String, Object?>> waitPendingNamed(
    String displayName,
    Duration timeout,
  ) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final requests = await pendingRequests(backendBase!, hostSessionId);
      for (final request in requests) {
        if (request['displayName'] == displayName) return request;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw TimeoutException(
      'Timed out waiting for pending join request "$displayName".',
    );
  }

  Future<void> stop() async {
    for (final process in <ManagedProcess?>[host, relay, backend]) {
      await process?.stop();
    }
  }
}

class ManagedProcess {
  ManagedProcess._(this._process) {
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _onLine,
          onError: (Object error) {
            _output.add('STDOUT ERROR: $error');
          },
        );
    _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _onLine,
          onError: (Object error) {
            _output.add('STDERR ERROR: $error');
          },
        );
    _process.exitCode.then((code) {
      _exited = true;
      if (!_exit.isCompleted) _exit.complete(code);
    });
  }

  final Process _process;
  final List<String> _output = <String>[];
  final List<Map<String, Object?>> _events = <Map<String, Object?>>[];
  final Completer<int> _exit = Completer<int>();
  bool _exited = false;

  int get pid => _process.pid;

  String get output => _output.join('\n');

  static Future<ManagedProcess> start(
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    return ManagedProcess._(process);
  }

  void _onLine(String line) {
    _output.add(line);
    try {
      final decoded = jsonDecode(line);
      if (decoded is Map<String, dynamic>) {
        _events.add(decoded.cast<String, Object?>());
      }
    } catch (_) {}
  }

  Future<Map<String, Object?>> waitForEvent(
    String type,
    Duration timeout, {
    bool Function(Map<String, Object?> event)? where,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      for (final event in _events) {
        if (event['type'] == type && (where == null || where(event))) {
          return event;
        }
      }
      if (_exited) {
        throw StateError(
          'Process $pid exited before emitting "$type".\n$output',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    throw TimeoutException(
      'Timed out waiting for "$type" on process $pid.\n$output',
    );
  }

  Future<int> waitForExit(Duration timeout) async {
    return _exit.future.timeout(
      timeout,
      onTimeout: () {
        _process.kill(ProcessSignal.sigkill);
        throw TimeoutException('Process $pid did not exit.');
      },
    );
  }

  Future<void> sendLine(String line) async {
    _process.stdin.write('$line\n');
    await _process.stdin.flush();
  }

  Future<void> stop() async {
    if (_exited) return;
    _process.kill(ProcessSignal.sigterm);
    try {
      await _exit.future.timeout(const Duration(seconds: 3));
    } catch (_) {
      _process.kill(ProcessSignal.sigkill);
      await _exit.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => -1,
      );
    }
  }
}

String get root => Directory.current.path;

Future<ManagedProcess> _startDart(
  String script,
  List<String> args, {
  String? workingDirectory,
  Map<String, String>? environment,
}) {
  return ManagedProcess.start(
    <String>[File(script).absolute.path, ...args],
    workingDirectory: workingDirectory ?? Directory.current.path,
    environment: environment,
  );
}
