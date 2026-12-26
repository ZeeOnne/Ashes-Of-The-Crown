import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'control_protocol.dart';

/// A raw, unencrypted duplex byte transport (a TCP socket or a paired relay
/// stream). The secure channel wraps one of these; [SocketByteLink] exposes
/// the same transport as a plain [ByteLink] for LAN play.
abstract class RawDuplex {
  /// Incoming bytes. Single subscription.
  Stream<Uint8List> get incoming;

  /// Queues bytes for delivery, preserving order.
  void add(List<int> data);

  /// Waits until queued bytes have been handed to the transport.
  Future<void> flush();

  /// Closes the transport after a best-effort flush.
  Future<void> close();

  /// Closes the transport immediately.
  void destroy();
}

/// [RawDuplex] backed by a TCP [Socket].
class SocketRawDuplex implements RawDuplex {
  SocketRawDuplex(this.socket);

  final Socket socket;
  bool _closed = false;

  @override
  Stream<Uint8List> get incoming => socket;

  @override
  void add(List<int> data) {
    if (_closed) return;
    try {
      socket.add(data);
    } catch (_) {
      destroy();
    }
  }

  @override
  Future<void> flush() async {
    if (_closed) return;
    // TCP delivers buffered writes; an explicit flush is avoided here because
    // flushing a Socket that has an active read subscription rebinds its sink
    // and makes later writes fail with "StreamSink is bound to a stream".
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await socket.flush().timeout(const Duration(milliseconds: 300));
    } catch (_) {
      // Ignore flush failures while closing.
    }
    try {
      await socket.close().timeout(const Duration(milliseconds: 500));
    } catch (_) {
      try {
        socket.destroy();
      } catch (_) {
        // Ignore destruction errors.
      }
    }
  }

  @override
  void destroy() {
    _closed = true;
    try {
      socket.destroy();
    } catch (_) {
      // Ignore destruction errors.
    }
  }
}

/// [RawDuplex] that first reads a newline-delimited control handshake from a
/// socket and then hands every following byte to a raw consumer (used for the
/// relay pairing handshake before the encrypted channel starts).
class ControlToRawDuplex implements RawDuplex {
  ControlToRawDuplex._(this._socket);

  final Socket _socket;
  final StreamController<Uint8List> _incoming = StreamController<Uint8List>();
  late final StreamSubscription<Uint8List> _subscription;
  final List<int> _lineBuffer = <int>[];
  final Completer<Map<String, Object?>> _pairing = Completer();
  bool _raw = false;
  bool _closed = false;

  /// Listens for the single control line expected before raw mode starts.
  static ControlToRawDuplex waitForPairing(
    Socket socket, {
    int maxLine = 4096,
  }) {
    final duplex = ControlToRawDuplex._(socket);
    duplex._subscription = socket.listen(
      (chunk) => duplex._onData(chunk, maxLine),
      onError: (Object error, StackTrace _) => duplex._fail(error),
      onDone: duplex._onDone,
      cancelOnError: true,
    );
    return duplex;
  }

  /// Completes with the decoded pairing acknowledgement, then switches to raw
  /// mode. Any bytes received after the acknowledgement line are replayed to
  /// [incoming] in order.
  Future<Map<String, Object?>> get paired async {
    final message = await _pairing.future;
    _raw = true;
    if (_lineBuffer.isNotEmpty) {
      _incoming.add(Uint8List.fromList(_lineBuffer));
      _lineBuffer.clear();
    }
    return message;
  }

  void _onData(Uint8List chunk, int maxLine) {
    if (_raw) {
      if (!_incoming.isClosed) _incoming.add(chunk);
      return;
    }
    _lineBuffer.addAll(chunk);
    final newline = _lineBuffer.indexOf(0x0a);
    if (newline == -1) {
      if (_lineBuffer.length > maxLine) {
        _fail(
          const FormatException('Relay control response exceeded the limit.'),
        );
      }
      return;
    }
    if (newline > maxLine) {
      _fail(
        const FormatException('Relay control response exceeded the limit.'),
      );
      return;
    }
    final bytes = List<int>.from(_lineBuffer.sublist(0, newline));
    _lineBuffer.removeRange(0, newline + 1);
    try {
      final decoded = decodeControlLine(bytes);
      if (!_pairing.isCompleted) _pairing.complete(decoded);
    } catch (error) {
      _fail(error);
    }
  }

  void _onDone() {
    if (!_pairing.isCompleted) {
      _pairing.completeError(
        const SocketException(
          'The relay closed the connection during pairing.',
        ),
      );
    }
    if (!_incoming.isClosed) unawaited(_incoming.close());
  }

  void _fail(Object error) {
    if (!_pairing.isCompleted) _pairing.completeError(error);
    if (!_incoming.isClosed) _incoming.addError(error);
    destroy();
  }

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  void add(List<int> data) {
    if (_closed) return;
    try {
      _socket.add(data);
    } catch (_) {
      destroy();
    }
  }

  @override
  Future<void> flush() async {
    if (_closed) return;
    // TCP delivers buffered writes; an explicit flush is intentionally not
    // issued here for the same reason as [SocketRawDuplex.flush].
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _socket.flush().timeout(const Duration(milliseconds: 300));
      await _socket.close().timeout(const Duration(milliseconds: 500));
    } catch (_) {
      try {
        _socket.destroy();
      } catch (_) {
        // Ignore.
      }
    }
    await _subscription.cancel().catchError((Object _) {});
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  void destroy() {
    if (_closed) return;
    _closed = true;
    try {
      _socket.destroy();
    } catch (_) {
      // Ignore.
    }
    unawaited(_subscription.cancel().catchError((Object _) {}));
    if (!_incoming.isClosed) unawaited(_incoming.close());
  }
}

/// [RawDuplex] backed by a TCP [Socket] that flushes explicitly on demand.
///
/// Used by the secure channel's direct Socket transport. Unlike
/// [SocketRawDuplex] (which skips explicit flushing to avoid rebinding the
/// socket sink after a read subscription in the plain LAN path), this adapter
/// preserves the direct secure-channel behavior of flushing handshake frames.
class SocketFlushDuplex implements RawDuplex {
  SocketFlushDuplex(this._socket);

  final Socket _socket;
  bool _closed = false;

  @override
  Stream<Uint8List> get incoming => _socket;

  @override
  void add(List<int> data) {
    if (_closed) return;
    try {
      _socket.add(data);
    } catch (_) {
      destroy();
    }
  }

  @override
  Future<void> flush() async {
    if (_closed) return;
    try {
      await _socket.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _socket.flush();
    } catch (_) {}
    try {
      await _socket.close();
    } catch (_) {}
  }

  @override
  void destroy() {
    if (_closed) return;
    _closed = true;
    try {
      _socket.destroy();
    } catch (_) {}
  }
}
