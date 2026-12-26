import 'dart:convert';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/infrastructure/networking/message_framer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessageFramer', () {
    test('wraps a payload in a 4-byte big-endian length prefix', () {
      final payload = utf8.encode('{"hello":"world"}');
      final frame = MessageFramer.encodeFrame(payload);

      expect(frame.length, payload.length + 4);
      final length = ByteData.sublistView(frame, 0, 4).getUint32(0, Endian.big);
      expect(length, payload.length);
      expect(frame.sublist(4), payload);

      final framer = MessageFramer();
      final frames = framer.addChunk(frame);
      expect(frames, hasLength(1));
      expect(frames.single, payload);
      expect(framer.bufferedBytes, 0);
    });

    test('reassembles one frame delivered one byte at a time', () {
      final payload = utf8.encode('fragmented message payload');
      final frame = MessageFramer.encodeFrame(payload);
      final framer = MessageFramer();
      final collected = <List<int>>[];

      for (var i = 0; i < frame.length; i++) {
        final frames = framer.addChunk([frame[i]]);
        expect(frames.length, lessThanOrEqualTo(1));
        collected.addAll(frames);
      }

      expect(collected, [payload]);
      expect(framer.bufferedBytes, 0);
    });

    test('returns every frame combined in a single chunk', () {
      final payloads = [
        utf8.encode('first'),
        utf8.encode('second message'),
        utf8.encode('third'),
      ];
      final combined = <int>[
        for (final payload in payloads) ...MessageFramer.encodeFrame(payload),
      ];
      final framer = MessageFramer();

      final frames = framer.addChunk(combined);

      expect(frames, payloads);
      expect(framer.bufferedBytes, 0);
    });

    test(
      'buffers partial trailing frames and returns them on the next chunk',
      () {
        final first = MessageFramer.encodeFrame(utf8.encode('one'));
        final second = MessageFramer.encodeFrame(utf8.encode('two'));
        final framer = MessageFramer();

        final split = [...first, ...second.sublist(0, 5)];
        expect(framer.addChunk(split), [utf8.encode('one')]);
        expect(framer.bufferedBytes, 5);

        final remainder = framer.addChunk(second.sublist(5));
        expect(remainder, [utf8.encode('two')]);
        expect(framer.bufferedBytes, 0);
      },
    );

    test('accepts an empty chunk without changing buffered state', () {
      final framer = MessageFramer();
      final frame = MessageFramer.encodeFrame(utf8.encode('partial'));
      expect(framer.addChunk(frame.sublist(0, 2)), isEmpty);
      expect(framer.addChunk(const []), isEmpty);
      expect(framer.bufferedBytes, 2);
      expect(framer.addChunk(frame.sublist(2)), [utf8.encode('partial')]);
    });

    test('rejects zero-length frames', () {
      final framer = MessageFramer();
      expect(
        () => framer.addChunk(const [0, 0, 0, 0]),
        throwsA(isA<FrameFormatException>()),
      );
      expect(framer.bufferedBytes, 0);
      // The framer stays failed until reset.
      expect(
        () => framer.addChunk(const [0, 0, 0, 1, 65]),
        throwsA(isA<FrameFormatException>()),
      );
      framer.reset();
      expect(framer.addChunk(const [0, 0, 0, 1, 65]), [
        [65],
      ]);
    });

    test('rejects frames larger than the configured maximum', () {
      final oversized = ByteData(4);
      oversized.setUint32(0, MessageFramer.maxFrameBytes + 1, Endian.big);
      final framer = MessageFramer();
      expect(
        () => framer.addChunk(oversized.buffer.asUint8List()),
        throwsA(
          isA<FrameFormatException>().having(
            (error) => error.message,
            'message',
            contains('exceeds'),
          ),
        ),
      );
      expect(framer.bufferedBytes, 0);
    });

    test('refuses to encode a frame larger than the maximum', () {
      final payload = Uint8List(MessageFramer.maxFrameBytes + 1);
      expect(
        () => MessageFramer.encodeFrame(payload),
        throwsA(isA<FrameFormatException>()),
      );
      final atLimit = Uint8List(MessageFramer.maxFrameBytes);
      expect(
        MessageFramer.encodeFrame(atLimit).length,
        MessageFramer.maxFrameBytes + 4,
      );
    });
  });
}
