import 'dart:io';
import 'dart:typed_data';

import 'raw_duplex.dart';

/// A duplex stream of bytes to one remote peer.
///
/// The LAN transport uses a raw [Socket]; private online sessions wrap the
/// socket in the end-to-end encrypted `SecureByteLink` (or a relay socket that
/// carries the same encrypted channel). The authoritative host and client
/// protocol layers only need this small abstraction, so LAN and online play
/// share the same lobby and gameplay code.
abstract class ByteLink {
  /// Incoming bytes. Single subscription.
  Stream<Uint8List> get incoming;

  /// Queues bytes for delivery to the peer, preserving order.
  void add(List<int> data);

  /// Waits until queued bytes have been handed to the transport.
  Future<void> flush();

  /// Flushes queued bytes and closes the connection gracefully.
  Future<void> close();

  /// Closes the connection immediately without flushing.
  void destroy();
}

/// [ByteLink] backed directly by a TCP [Socket] (LAN play).
class SocketByteLink implements ByteLink {
  SocketByteLink(Socket socket) : _raw = SocketRawDuplex(socket);

  final RawDuplex _raw;

  @override
  Stream<Uint8List> get incoming => _raw.incoming;

  @override
  void add(List<int> data) => _raw.add(data);

  @override
  Future<void> flush() => _raw.flush();

  @override
  Future<void> close() => _raw.close();

  @override
  void destroy() => _raw.destroy();
}
