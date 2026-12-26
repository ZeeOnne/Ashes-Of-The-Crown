import '../random/seeded_random.dart';

/// Generates world seeds for New Game setups.
///
/// Seeding gameplay is always deterministic: the generated number is just an
/// integer chosen once at setup and stored in the game configuration. An
/// explicit [entropy] value produces a repeatable seed, which keeps tests
/// deterministic.
class SeedGenerator {
  const SeedGenerator._();

  /// Smallest seed accepted for text entry (signed 32-bit minimum).
  static const int minAcceptedSeed = -2147483648;

  /// Largest seed accepted for text entry (unsigned 32-bit maximum).
  static const int maxAcceptedSeed = 0xFFFFFFFF;

  /// Returns a positive 32-bit seed derived from [entropy], or from the
  /// current time when [entropy] is omitted.
  static int generate({int? entropy}) {
    final source = entropy ?? DateTime.now().microsecondsSinceEpoch;
    final folded = (source ^ (source >> 32)) & 0xFFFFFFFF;
    final value = SeededRandom(folded).nextUint32();
    return value == 0 ? 1 : value;
  }

  /// Whether [value] lies in the range accepted by seed entry fields.
  static bool isAccepted(int value) =>
      value >= minAcceptedSeed && value <= maxAcceptedSeed;
}
