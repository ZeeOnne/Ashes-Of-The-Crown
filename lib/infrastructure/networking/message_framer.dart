import 'dart:typed_data';

/// Thrown when a byte stream cannot be decoded as valid framed messages.
class FrameFormatException implements Exception {
  const FrameFormatException(this.message);

  final String message;

  @override
  String toString() => 'FrameFormatException: $message';
}

/// Length-prefixed framing for TCP streams.
///
/// Every frame is a 4-byte big-endian unsigned length followed by exactly that
/// many UTF-8 JSON payload bytes. TCP is a byte stream, so [addChunk] buffers
/// partial frames and returns every complete frame contained in the received
/// bytes, whether they arrived split across reads or combined in one read.
class MessageFramer {
  /// Number of bytes in the length prefix.
  static const int headerLength = 4;

  /// Hard upper bound on one frame, protecting the host from oversized input.
  static const int maxFrameBytes = 64 * 1024;

  final List<int> _buffer = <int>[];
  bool _failed = false;

  /// Number of buffered bytes waiting for the rest of a frame.
  int get bufferedBytes => _buffer.length;

  /// Wraps [payload] in a length-prefixed frame.
  static Uint8List encodeFrame(List<int> payload) {
    if (payload.length > maxFrameBytes) {
      throw FrameFormatException(
        'Frame of ${payload.length} bytes exceeds the $maxFrameBytes byte limit.',
      );
    }
    final frame = Uint8List(headerLength + payload.length);
    final header = ByteData.sublistView(frame, 0, headerLength);
    header.setUint32(0, payload.length, Endian.big);
    frame.setRange(headerLength, frame.length, payload);
    return frame;
  }

  /// Adds bytes read from a socket and returns every complete frame payload.
  ///
  /// Throws [FrameFormatException] when a frame announces zero bytes, exceeds
  /// [maxFrameBytes], or the framer was previously invalidated. Call [reset]
  /// before reusing it after a failure.
  List<Uint8List> addChunk(List<int> chunk) {
    if (_failed) {
      throw const FrameFormatException('Framer is in a failed state.');
    }
    if (chunk.isNotEmpty) _buffer.addAll(chunk);
    final frames = <Uint8List>[];
    while (_buffer.length >= headerLength) {
      final length =
          (_buffer[0] << 24) |
          (_buffer[1] << 16) |
          (_buffer[2] << 8) |
          _buffer[3];
      if (length <= 0) {
        _failed = true;
        _buffer.clear();
        throw FrameFormatException('Invalid frame length $length.');
      }
      if (length > maxFrameBytes) {
        _failed = true;
        _buffer.clear();
        throw FrameFormatException(
          'Frame length $length exceeds the $maxFrameBytes byte limit.',
        );
      }
      final total = headerLength + length;
      if (_buffer.length < total) break;
      frames.add(Uint8List.fromList(_buffer.sublist(headerLength, total)));
      _buffer.removeRange(0, total);
    }
    return frames;
  }

  /// Discards buffered bytes and clears a failed state.
  void reset() {
    _buffer.clear();
    _failed = false;
  }
}
