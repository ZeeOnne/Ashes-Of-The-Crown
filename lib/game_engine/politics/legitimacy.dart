/// A bounded legitimacy score reflecting the recognized right to rule.
///
/// Legitimacy is always clamped to the inclusive range [0, 100]. Every change
/// is attributed to a source so the cause is transparent and deterministic.
class Legitimacy {
  /// Minimum legitimate score. A ruler with no recognition has no claim.
  static const int min = 0;

  /// Maximum legitimate score. Beyond this no further recognition is possible.
  static const int max = 100;

  const Legitimacy._(this.value);

  /// Creates a legitimacy score, clamping [value] to [min]..[max].
  factory Legitimacy(int value) => Legitimacy._(value.clamp(min, max));

  /// The current score, always within [min]..[max].
  final int value;

  /// Returns a new legitimacy increased by [amount], never exceeding [max].
  Legitimacy gain(int amount) {
    if (amount < 0) return this;
    return Legitimacy(value + amount);
  }

  /// Returns a new legitimacy decreased by [amount], never below [min].
  Legitimacy lose(int amount) {
    if (amount < 0) return this;
    return Legitimacy(value - amount);
  }

  /// Whether the score is high enough to be considered a recognized claimant.
  bool get isRecognized => value >= 25;

  /// Whether the score meets the minimum for attempting restoration.
  bool get qualifiesForRestoration => value >= 75;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Legitimacy && other.value == value;
  }

  @override
  int get hashCode => value;

  @override
  String toString() => 'Legitimacy($value)';
}

/// The acknowledged reason a legitimacy score increased.
enum LegitimacyGainSource {
  diplomaticRecognition,
  alliance,
  regionalSupport,
  politicalNegotiation,
  treatyHonored,
  territoryControl,
  politicalObjective,
}

/// The acknowledged reason a legitimacy score decreased.
enum LegitimacyLossSource {
  treatyBroken,
  agreementViolated,
  territoryLost,
  scandal,
  failedCommitment,
  aggressiveAction,
}

/// A single recorded legitimacy change with its cause and magnitude.
class LegitimacyChange {
  const LegitimacyChange({
    required this.turn,
    required this.playerId,
    required this.gain,
    required this.delta,
    required this.source,
    this.description,
  });

  final int turn;
  final String playerId;
  /// Whether this change increased (true) or decreased (false) legitimacy.
  final bool gain;
  /// Magnitude of the change, always positive.
  final int delta;
  /// The classified source of the change.
  final Object source;
  /// Human-readable explanation of the change.
  final String? description;

  @override
  String toString() =>
      'LegitimacyChange(turn: $turn, player: $playerId, '
      '${gain ? 'gain' : 'loss'}: $delta, source: $source)';
}

/// The default legitimacy every ruler begins with after the fall of the Crown.
const int startingLegitimacy = 20;
