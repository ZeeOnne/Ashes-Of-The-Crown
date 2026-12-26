import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'control_protocol.dart';
import 'crypto_helpers.dart';

/// Wire-protocol message types for the relay service.
abstract class RelayMessageType {
  static const String open = 'open';
  static const String attach = 'attach';
  static const String paired = 'paired';
  static const String error = 'error';
  static const String close = 'close';
}

/// Wire-protocol JSON field names.
abstract class RelayField {
  static const String type = 'type';
  static const String channelId = 'channelId';
  static const String joinToken = 'joinToken';
  static const String status = 'status';
  static const String message = 'message';
}

/// Default port for the local development relay service.
const int defaultRelayPort = 40502;

/// Local development relay service.
///
/// Pairs two opaque byte streams (a host and an approved joiner) so that
/// players behind NATs that block direct connections can still reach the
/// authoritative game server through an encrypted tunnel. The relay never
/// sees plaintext game data: the end-to-end encrypted `SecureByteLink` runs
/// through it.
///
/// A pairing is opened by the host with a random [channelId] and
/// [joinToken]; the joiner attaches with the same pair. The relay then pipes
/// bytes in both directions and cleans up the pairing when either side
/// disconnects.
///
/// This is a development service bound to loopback. It is not a public
/// endpoint and does not provide Internet multiplayer on its own.
class RelayService {
  RelayService({required this._port});

  final int _port;

  ServerSocket? _server;
  StreamSubscription<Socket>? _acceptSubscription;
  final Map<String, _RelayPairing> _pairings = <String, _RelayPairing>{};
  bool _running = false;
  bool _closing = false;
  int? _boundPort;

  int get port => _boundPort ?? _port;

  bool get isRunning => _running;

  /// Binds to loopback and begins accepting connections.
  Future<void> start() async {
    if (_running || _closing) return;
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _port,
      );
      _server = server;
      _boundPort = server.port;
      _running = true;
      _acceptSubscription = server.listen(_handleConnection);
    } on SocketException catch (error) {
      throw StateError(
        'Could not bind relay service to port $_port: ${error.message}',
      );
    }
  }

  /// Stops accepting connections, closes all pairings and connections.
  Future<void> stop() async {
    if (!_running && _pairings.isEmpty) return;
    _closing = true;
    _running = false;
    await _acceptSubscription?.cancel().catchError((Object _) {});
    for (final pairing in _pairings.values.toList()) {
      _closePairing(pairing);
    }
    _pairings.clear();
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close();
      } catch (_) {}
    }
    _closing = false;
  }

  void _handleConnection(Socket socket) {
    if (!_running || _closing) {
      socket.destroy();
      return;
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    _readFirstLine(socket);
  }

  /// Reads the first control line, then pipes raw bytes between the paired
  /// sockets. Returns a stream of raw bytes (remainder of the first chunk
  /// after the newline plus all subsequent data).
  Future<void> _readFirstLine(Socket socket) async {
    final buffer = <int>[];
    final completer = Completer<Map<String, Object?>>();
    final rawController = StreamController<Uint8List>(sync: true);

    void onData(Uint8List chunk) {
      buffer.addAll(chunk);
      if (completer.isCompleted) {
        // Past the control line: all bytes are raw.
        if (!rawController.isClosed) rawController.add(chunk);
        return;
      }
      final newline = buffer.indexOf(0x0a);
      if (newline == -1) {
        if (buffer.length > maxControlLineBytes) _closeSocket(socket);
        return;
      }
      final line = List<int>.from(buffer.sublist(0, newline));
      buffer.removeRange(0, newline + 1);
      final Map<String, Object?> decoded;
      try {
        decoded = decodeControlLine(line);
      } on FormatException {
        _closeSocket(socket);
        return;
      }
      completer.complete(decoded);
      if (buffer.isNotEmpty) {
        rawController.add(Uint8List.fromList(buffer));
        buffer.clear();
      }
    }

    socket.listen(
      onData,
      onError: (Object _, StackTrace _) => _closeSocket(socket),
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            const SocketException(
              'The relay connection closed before a full line arrived.',
            ),
          );
        }
        if (!rawController.isClosed) unawaited(rawController.close());
      },
      cancelOnError: true,
    );

    try {
      final decoded = await completer.future;
      _onFirstLine(socket, decoded, rawController.stream);
    } catch (error) {
      _closeSocket(socket);
      unawaited(rawController.close());
    }
  }

  void _onFirstLine(
    Socket socket,
    Map<String, Object?> decoded,
    Stream<Uint8List> raw,
  ) {
    final type = decoded[RelayField.type];
    if (type is! String) {
      _reject(socket, 'The relay control line was not a JSON object.');
      return;
    }
    switch (type) {
      case RelayMessageType.open:
        final channelId = decoded[RelayField.channelId];
        final joinToken = decoded[RelayField.joinToken];
        if (channelId is! String ||
            joinToken is! String ||
            channelId.isEmpty ||
            joinToken.isEmpty) {
          _reject(socket, 'channelId and joinToken are required.');
          return;
        }
        if (_pairings.containsKey(channelId)) {
          _reject(socket, 'The pairing is already open.');
          return;
        }
        final pairing = _RelayPairing(
          channelId: channelId,
          joinToken: joinToken,
          host: socket,
          hostRaw: raw,
        );
        _pairings[channelId] = pairing;
        socket.add(
          _encodeLine(<String, Object?>{
            RelayField.type: RelayMessageType.paired,
            RelayField.channelId: channelId,
            RelayField.joinToken: joinToken,
            RelayField.status: 'waiting',
          }),
        );
        _startPiping(pairing);
      case RelayMessageType.attach:
        final channelId = decoded[RelayField.channelId];
        final joinToken = decoded[RelayField.joinToken];
        if (channelId is! String ||
            joinToken is! String ||
            channelId.isEmpty ||
            joinToken.isEmpty) {
          _reject(socket, 'channelId and joinToken are required.');
          return;
        }
        final existing = _pairings[channelId];
        if (existing == null) {
          _reject(socket, 'No open pairing with that channel id.');
          return;
        }
        if (existing.joinToken != joinToken) {
          _reject(socket, 'Invalid join token.');
          return;
        }
        if (existing.joiner != null) {
          _reject(socket, 'The pairing already has a joiner.');
          return;
        }
        existing.joiner = socket;
        existing.joinerRaw = raw;
        socket.add(
          _encodeLine(<String, Object?>{
            RelayField.type: RelayMessageType.paired,
            RelayField.channelId: channelId,
            RelayField.joinToken: joinToken,
            RelayField.status: 'paired',
          }),
        );
        _startPiping(existing);
      default:
        _reject(socket, 'Unknown relay message type "$type".');
    }
  }

  /// Sends a control error and closes the connection after flushing the
  /// error line so the peer observes the rejection instead of hanging.
  void _reject(Socket socket, String message) {
    socket.add(
      _encodeLine(<String, Object?>{
        RelayField.type: RelayMessageType.error,
        RelayField.message: message,
      }),
    );
    unawaited(
      socket.flush().then((_) => socket.destroy()).catchError((Object _) {}),
    );
  }

  void _startPiping(_RelayPairing pairing) {
    final joiner = pairing.joiner;
    final joinerRaw = pairing.joinerRaw;
    if (joiner == null || joinerRaw == null) return;
    _pipeStream(pairing.hostRaw, joiner, pairing);
    _pipeStream(joinerRaw, pairing.host, pairing);
  }

  void _pipeStream(Stream<Uint8List> from, Socket to, _RelayPairing pairing) {
    late StreamSubscription<Uint8List> sub;
    sub = from.listen(
      (chunk) {
        try {
          to.add(chunk);
        } catch (_) {
          sub.cancel().catchError((Object _) {});
          _closePairing(pairing);
        }
      },
      onError: (Object _, StackTrace _) {
        sub.cancel().catchError((Object _) {});
        _closePairing(pairing);
      },
      onDone: () {
        sub.cancel().catchError((Object _) {});
        _closePairing(pairing);
      },
      cancelOnError: true,
    );
  }

  Uint8List _encodeLine(Map<String, Object?> message) {
    return encodeControlLine(message);
  }

  void _closeSocket(Socket socket) {
    try {
      socket.destroy();
    } catch (_) {}
  }

  void _closePairing(_RelayPairing pairing) {
    _pairings.remove(pairing.channelId);
    final host = pairing.host;
    final joiner = pairing.joiner;
    // Both sockets are already in raw opaque-byte mode. Never inject a
    // plaintext control line into the encrypted byte stream; just tear the
    // pairing down so both ends fail closed.
    try {
      host.destroy();
    } catch (_) {}
    try {
      joiner?.destroy();
    } catch (_) {}
  }
}

/// One host/joiner pairing opened by the relay service.
class _RelayPairing {
  _RelayPairing({
    required this.channelId,
    required this.joinToken,
    required this.host,
    required this.hostRaw,
  });

  final String channelId;
  final String joinToken;
  final Socket host;
  final Stream<Uint8List> hostRaw;
  Socket? joiner;
  Stream<Uint8List>? joinerRaw;
}

/// Generates cryptographically secure relay channel identifiers.
class RelayChannelGenerator {
  static const int channelIdBytes = 16;
  static const int joinTokenBytes = 32;

  static String generateChannelId() {
    return base64UrlEncode(secureRandomBytes(channelIdBytes)).substring(0, 22);
  }

  static String generateJoinToken() {
    return base64UrlEncode(secureRandomBytes(joinTokenBytes)).substring(0, 43);
  }
}
