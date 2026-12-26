// Acceptance harness: standalone local RelayService process.
//
// Usage: dart tool/acceptance/relay_entrypoint.dart --port=<port>

import 'dart:async';

import 'package:ashes_of_the_crown/infrastructure/networking/relay_service.dart';

import 'acceptance_util.dart';

Future<void> main(List<String> args) async {
  final portArg = args.where((arg) => arg.startsWith('--port=')).firstOrNull;
  final port = int.parse(portArg?.substring('--port='.length) ?? '40502');
  final relay = RelayService(port: port);
  await relay.start();
  printJson('relay-ready', <String, Object?>{'port': relay.port});

  await Future<void>.delayed(const Duration(days: 365));
  await relay.stop();
}
