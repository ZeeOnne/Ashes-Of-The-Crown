/// Small, platform-independent deterministic pseudo-random generator.
///
/// The engine deliberately avoids `dart:math`'s `Random` for seeded game
/// content: its algorithm is an implementation detail that could change
/// between SDK versions. This generator uses xorshift32 over a 32-bit state,
/// so the same seed produces the same sequence on every platform and Dart
/// version.
class SeededRandom {
  factory SeededRandom(int seed) {
    final normalized = _normalizeSeed(seed);
    return SeededRandom._(normalized);
  }

  SeededRandom._(this.seed) : _state = seed;

  static const int _mask32 = 0xFFFFFFFF;
  static const int _zeroSeedFallback = 0x6D2B79F5;

  /// The normalized 32-bit seed this generator was created with.
  final int seed;

  int _state;

  static int _normalizeSeed(int seed) {
    final masked = seed & _mask32;
    return masked == 0 ? _zeroSeedFallback : masked;
  }

  /// Returns the next unsigned 32-bit integer.
  int nextUint32() {
    var x = _state;
    x ^= (x << 13) & _mask32;
    x ^= x >> 17;
    x ^= (x << 5) & _mask32;
    _state = x & _mask32;
    return _state;
  }

  /// Returns a uniform integer in `[0, max)`.
  ///
  /// Uses rejection sampling so every value is equally likely.
  int nextInt(int max) {
    if (max <= 0) {
      throw RangeError.value(max, 'max', 'must be greater than zero');
    }
    if (max > 0x100000000) {
      throw RangeError.value(max, 'max', 'must fit in 32 bits');
    }
    final limit = (0x100000000 ~/ max) * max;
    int value;
    do {
      value = nextUint32();
    } while (value >= limit);
    return value % max;
  }

  /// Returns `true` or `false` with equal probability.
  bool nextBool() => nextUint32() & 1 == 1;

  /// Returns a uniform double in `[0, 1)`.
  double nextDouble() => nextUint32() / 4294967296.0;

  /// Picks one element from a non-empty list.
  T pick<T>(List<T> items) {
    if (items.isEmpty) {
      throw ArgumentError.value(items, 'items', 'must not be empty');
    }
    return items[nextInt(items.length)];
  }

  /// Returns a new list containing [items] in a deterministically shuffled
  /// order (Fisher-Yates). The input list is not modified.
  List<T> shuffled<T>(Iterable<T> items) {
    final result = items.toList();
    for (var i = result.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final temp = result[i];
      result[i] = result[j];
      result[j] = temp;
    }
    return result;
  }
}
