// Acceptance harness: direct RelayService protocol probe for unauthorized
// attach, duplicate attachment, wrong join token, and data piping.
//
// Usage: dart tool/acceptance/acceptance_relay_probe.dart --port=<port>

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'acceptance_util.dart';

class RelayProbeClient {
  RelayProbeClient(this._socket);

  final Socket _socket;
  final StringBuffer _buffer = StringBuffer();
  final List<String> _lines = <String>[];
  final List<Completer<String>> _readers = <Completer<String>>[];
  bool _closed = false;

  static Future<RelayProbeClient> connect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    final client = RelayProbeClient(socket);
    client._listen();
    return client;
  }

  void _listen() {
    _socket.listen(
      (data) {
        _buffer.write(utf8.decode(data));
        _emitAvailableLines();
      },
      onError: (Object _) {
        _closed = true;
        _failReaders(const SocketException('Relay connection closed.'));
      },
      onDone: () {
        _closed = true;
        _failReaders(const SocketException('Relay connection closed.'));
      },
      cancelOnError: true,
    );
  }

  void _emitAvailableLines() {
    var text = _buffer.toString();
    while (true) {
      final newline = text.indexOf('\n');
      if (newline == -1) break;
      final line = text.substring(0, newline).trim();
      _buffer
        ..clear()
        ..write(text.substring(newline + 1));
      _emitLine(line);
      text = _buffer.toString();
    }
  }

  void _emitLine(String line) {
    if (_readers.isNotEmpty) {
      _readers.removeAt(0).complete(line);
    } else {
      _lines.add(line);
    }
  }

  void _failReaders(Object error) {
    for (final reader in _readers.toList()) {
      if (!reader.isCompleted) reader.completeError(error);
    }
    _readers.clear();
  }

  Future<Map<String, Object?>> sendCommand(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    _socket.write('${jsonEncode(message)}\n');
    await _socket.flush();
    final line = await _readLine(timeout: timeout);
    return jsonDecode(line) as Map<String, Object?>;
  }

  Future<String> _readLine({Duration timeout = const Duration(seconds: 5)}) {
    if (_lines.isNotEmpty) {
      return Future<String>.value(_lines.removeAt(0));
    }
    final completer = Completer<String>();
    _readers.add(completer);
    return completer.future.timeout(
      timeout,
      onTimeout: () => throw TimeoutException(
        'Timed out reading relay line. buffer=${_buffer.toString()} pendingLines=${_lines.length}',
      ),
    );
  }

  void write(String value) {
    _socket.write(value);
  }

  Future<void> flush() => _socket.flush();

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
  }
}

Future<void> main(List<String> args) async {
  final args_ = parseArgs(args);
  final port = intArg(args_, 'port', 40502);
  final channelId = _randomToken(16);
  final joinToken = _randomToken(32);

  Future<RelayProbeClient> open() =>
      RelayProbeClient.connect('127.0.0.1', port);

  final host = await open();
  final attacker = await open();
  final duplicateOpener = await open();
  final joiner = await open();
  final unknownChannel = await open();
  try {
    final opened = await host.sendCommand(<String, Object?>{
      'type': 'open',
      'channelId': channelId,
      'joinToken': joinToken,
    });
    if (opened['type'] != 'paired' || opened['status'] != 'waiting') {
      throw StateError('Host did not receive a waiting pairing: $opened');
    }

    final wrongToken = await attacker.sendCommand(<String, Object?>{
      'type': 'attach',
      'channelId': channelId,
      'joinToken': '${joinToken}x',
    });
    if (wrongToken['type'] != 'error') {
      throw StateError('Wrong join token was accepted: $wrongToken');
    }

    final unknownChannelReply = await unknownChannel.sendCommand(
      <String, Object?>{
        'type': 'attach',
        'channelId': _randomToken(16),
        'joinToken': joinToken,
      },
    );
    await unknownChannel.close();
    if (unknownChannelReply['type'] != 'error') {
      throw StateError(
        'Unknown relay channel attach was accepted: $unknownChannelReply',
      );
    }

    final duplicateOpen = await duplicateOpener.sendCommand(<String, Object?>{
      'type': 'open',
      'channelId': channelId,
      'joinToken': joinToken,
    });
    if (duplicateOpen['type'] != 'error') {
      throw StateError('Duplicate relay open was accepted: $duplicateOpen');
    }
    await duplicateOpener.close();

    final paired = await joiner.sendCommand(<String, Object?>{
      'type': 'attach',
      'channelId': channelId,
      'joinToken': joinToken,
    });
    if (paired['type'] != 'paired' || paired['status'] != 'paired') {
      throw StateError('Joiner did not receive a paired response: $paired');
    }

    final duplicateJoiner = await open();
    final duplicateJoinerReply = await duplicateJoiner.sendCommand(
      <String, Object?>{
        'type': 'attach',
        'channelId': channelId,
        'joinToken': joinToken,
      },
    );
    await duplicateJoiner.close();
    if (duplicateJoinerReply['type'] != 'error') {
      throw StateError(
        'Duplicate joiner attachment was accepted: $duplicateJoinerReply',
      );
    }

    host.write('ping\n');
    await host._socket.flush();
    final echo = await joiner._readLine();
    if (echo != 'ping') {
      throw StateError('Relay did not forward host data: "$echo"');
    }
    joiner.write('pong\n');
    await joiner._socket.flush();
    final forwarded = await host._readLine();
    if (forwarded != 'pong') {
      throw StateError('Relay did not forward joiner data: "$forwarded"');
    }

    printJson('relay-probe', <String, Object?>{
      'passed': true,
      'wrongTokenRejected': wrongToken['type'] == 'error',
      'unknownChannelRejected': unknownChannelReply['type'] == 'error',
      'duplicateOpenRejected': duplicateOpen['type'] == 'error',
      'duplicateJoinerRejected': duplicateJoinerReply['type'] == 'error',
      'dataEcho': forwarded == 'pong',
      'channelId': channelId,
    });
  } finally {
    await host.close();
    await attacker.close();
    await duplicateOpener.close();
    await joiner.close();
    await unknownChannel.close();
  }
  exit(0);
}

String _randomToken(int bytes) {
  final random = Random.secure();
  final values = <int>[];
  while (values.length < bytes) {
    values.add(random.nextInt(256));
  }
  return base64UrlEncode(values).substring(0, bytes);
}
