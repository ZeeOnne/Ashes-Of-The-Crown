import 'package:ashes_signaling/ashes_signaling.dart';

import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;

void main() async {
  final app = buildApp();
  final host = SignalingConfig.listenHost;
  final port = SignalingConfig.listenPort;
  await shelf_io.serve(app, host, port);
  stdout.writeln(
    'Ashes of the Crown signaling backend listening on '
    '$host:$port (store=${SignalingConfig.store})',
  );
}
