import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SeededRandom', () {
    test('same seed produces the same sequence', () {
      final a = SeededRandom(12345);
      final b = SeededRandom(12345);

      for (var i = 0; i < 100; i++) {
        expect(a.nextUint32(), b.nextUint32());
      }
    });

    test('different seeds produce different sequences', () {
      final a = SeededRandom(1);
      final b = SeededRandom(2);

      final aValues = [for (var i = 0; i < 10; i++) a.nextUint32()];
      final bValues = [for (var i = 0; i < 10; i++) b.nextUint32()];
      expect(aValues, isNot(bValues));
    });

    test('handles zero and negative seeds deterministically', () {
      for (final seed in [0, -1, -123456789, 0x100000000]) {
        final a = SeededRandom(seed);
        final b = SeededRandom(seed);
        expect(a.seed, inInclusiveRange(1, 0xFFFFFFFF));
        for (var i = 0; i < 20; i++) {
          expect(a.nextUint32(), b.nextUint32());
        }
      }
      expect(SeededRandom(0).seed, SeededRandom(0x100000000).seed);
      expect(SeededRandom(-1).seed, SeededRandom(0xFFFFFFFF).seed);
    });

    test('nextInt stays in range and rejects invalid bounds', () {
      final random = SeededRandom(99);
      for (final max in [1, 2, 3, 7, 8, 100, 0x100000000]) {
        for (var i = 0; i < 50; i++) {
          expect(random.nextInt(max), inInclusiveRange(0, max - 1));
        }
      }
      expect(() => random.nextInt(0), throwsRangeError);
      expect(() => random.nextInt(-5), throwsRangeError);
      expect(() => random.nextInt(0x100000001), throwsRangeError);
    });

    test('nextBool, nextDouble, and pick stay within their contracts', () {
      final random = SeededRandom(7);
      for (var i = 0; i < 100; i++) {
        expect(random.nextBool(), isA<bool>());
        final value = random.nextDouble();
        expect(value, greaterThanOrEqualTo(0));
        expect(value, lessThan(1));
      }
      expect(random.pick(['only']), 'only');
      expect(() => random.pick(<int>[]), throwsArgumentError);
    });

    test('shuffled returns a deterministic permutation without mutation', () {
      final input = [1, 2, 3, 4, 5, 6, 7, 8];
      final snapshot = List<int>.from(input);

      final first = SeededRandom(42).shuffled(input);
      final second = SeededRandom(42).shuffled(input);
      final other = SeededRandom(43).shuffled(input);

      expect(first, second);
      expect(first, isNot(other));
      expect(input, snapshot);
      expect(first.toSet(), input.toSet());
      expect(first, hasLength(input.length));
    });
  });
}
