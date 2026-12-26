import 'dart:async';
import 'dart:io';

import 'package:ashes_of_the_crown/infrastructure/networking/relay_service.dart';

import 'acceptance_common.dart';

/// Standalone TCP relay process used by the local multi-process acceptance run.
Future<void> main(List<String> args) async {
  final parsed = parseArgs(args);
  final port = int.parse(parsed['port'] ?? '0');
  final service = RelayService(port: port);
  await service.start();
  emit(<String, Object?>{
    'event': 'relay_ready',
    'host': '127.0.0.1',
    'port': service.port,
    'pid': pid,
    'at': stamp(),
  });
  // Stay alive until killed (or stdin closes).
  final done = Completer<void>();
  ProcessSignal.sigint.watch().listen((_) {
    if (!done.isCompleted) done.complete();
  });
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
  }
  stdin.listen(
    (_) {},
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
  );
  await done.future;
  await service.stop();
}
