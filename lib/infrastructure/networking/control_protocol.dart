import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Maximum size of one newline-delimited JSON control message used by the
/// rendezvous and relay services. Kept small: these messages only carry
/// connection metadata, never game state.
const int maxControlLineBytes = 16 * 1024;

/// Encodes a JSON map as one UTF-8 line terminated by `\n`.
Uint8List encodeControlLine(Map<String, Object?> message) {
  final bytes = utf8.encode(jsonEncode(message));
  return Uint8List.fromList(<int>[...bytes, 0x0a]);
}

/// Decodes one control line (without the trailing newline) into a map.
Map<String, Object?> decodeControlLine(List<int> line) {
  if (line.length > maxControlLineBytes) {
    throw const FormatException('Control message exceeded the size limit.');
  }
  final decoded = jsonDecode(utf8.decode(line));
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Control message must be a JSON object.');
  }
  return decoded;
}

/// A single newline-delimited JSON control connection (client or server side).
///
/// Enforces a maximum line length so a hostile peer cannot grow the buffer
/// without bound. The optional [onClosed] callback fires once when the peer
/// disconnects or the connection fails.
class ControlConnection {
  ControlConnection._(this._socket) {
    _subscription = _socket.listen(
      _onData,
      onError: (Object error, StackTrace _) => _handleClosed(error),
      onDone: () => _handleClosed(null),
      cancelOnError: true,
    );
  }

  factory ControlConnection.attach(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional socket option.
    }
    return ControlConnection._(socket);
  }

  final Socket _socket;
  late final StreamSubscription<Uint8List> _subscription;
  final List<int> _buffer = <int>[];
  bool _closed = false;
  bool _failed = false;

  /// Called for every complete decoded control message.
  void Function(Map<String, Object?> message)? onMessage;

  /// Called once when the connection ends. [error] is non-null for malformed
  /// input or socket errors.
  void Function(Object? error)? onClosed;

  bool get isClosed => _closed;

  void _onData(Uint8List chunk) {
    if (_closed || _failed) return;
    _buffer.addAll(chunk);
    while (true) {
      final newline = _buffer.indexOf(0x0a);
      if (newline == -1) {
        if (_buffer.length > maxControlLineBytes) {
          _fail(
            const FormatException('Control message exceeded the size limit.'),
          );
        }
        return;
      }
      if (newline > maxControlLineBytes) {
        _fail(
          const FormatException('Control message exceeded the size limit.'),
        );
        return;
      }
      final line = List<int>.from(_buffer.sublist(0, newline));
      _buffer.removeRange(0, newline + 1);
      Map<String, Object?> message;
      try {
        message = decodeControlLine(line);
      } catch (error) {
        _fail(error);
        return;
      }
      final handler = onMessage;
      if (handler != null) {
        try {
          handler(message);
        } catch (error) {
          _fail(error);
          return;
        }
      }
      if (_closed || _failed) return;
    }
  }

  void _fail(Object error) {
    if (_closed) return;
    _failed = true;
    _closed = true;
    final callback = onClosed;
    onClosed = null;
    onMessage = null;
    try {
      _socket.destroy();
    } catch (_) {
      // Ignore.
    }
    unawaited(_subscription.cancel().catchError((Object _) {}));
    callback?.call(error);
  }

  void _handleClosed(Object? error) {
    if (_closed) return;
    _closed = true;
    final callback = onClosed;
    onClosed = null;
    onMessage = null;
    callback?.call(error);
  }

  /// Sends [message] or returns `false` when the connection is already closed.
  bool send(Map<String, Object?> message) {
    if (_closed || _failed) return false;
    try {
      _socket.add(encodeControlLine(message));
      return true;
    } catch (_) {
      _fail(const SocketException('The control connection is closed.'));
      return false;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final callback = onClosed;
    onClosed = null;
    onMessage = null;
    try {
      await _socket.flush().timeout(const Duration(milliseconds: 300));
    } catch (_) {
      // Best effort.
    }
    try {
      await _socket.close().timeout(const Duration(milliseconds: 500));
    } catch (_) {
      try {
        _socket.destroy();
      } catch (_) {
        // Ignore.
      }
    }
    try {
      await _subscription.cancel();
    } catch (_) {
      // Ignore.
    }
    callback?.call(null);
  }

  void destroy() {
    if (_closed) return;
    _closed = true;
    final callback = onClosed;
    onClosed = null;
    onMessage = null;
    try {
      _socket.destroy();
    } catch (_) {
      // Ignore.
    }
    unawaited(_subscription.cancel().catchError((Object _) {}));
    callback?.call(null);
  }
}
