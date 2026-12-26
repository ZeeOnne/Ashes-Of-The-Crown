/// Diplomatic relationship state shared symmetrically by a pair of players.
///
/// A single record exists for every unordered pair of players, so the
/// relationship is inherently symmetric and contradictory states (for example
/// allied and hostile at once) cannot occur.
enum RelationshipState {
  /// No formal arrangement; the default state between two rulers.
  neutral,

  /// A positive standing, short of a formal alliance.
  friendly,

  /// A formal alliance with mutual defence and diplomatic benefits.
  allied,

  /// Open hostility; signatories may not cooperate.
  hostile,
}

/// The immutable diplomatic relationship between one pair of players.
///
/// [playerA] is the lexicographically smaller player id and [playerB] the
/// larger, so every pair has exactly one canonical key
/// (`"$playerA:$playerB"`). [reputation] is shared by both signatories and may
/// be negative.
class DiplomaticRelation {
  const DiplomaticRelation({
    required this.playerA,
    required this.playerB,
    this.state = RelationshipState.neutral,
    this.reputation = 0,
  });

  /// The lexicographically smaller player id.
  final String playerA;

  /// The lexicographically larger player id.
  final String playerB;

  /// Current relationship state.
  final RelationshipState state;

  /// Shared diplomatic reputation between the two players.
  final int reputation;

  /// Canonical key for this unordered pair.
  String get pairKey => '$playerA:$playerB';

  DiplomaticRelation copyWith({
    String? playerA,
    String? playerB,
    RelationshipState? state,
    int? reputation,
  }) {
    return DiplomaticRelation(
      playerA: playerA ?? this.playerA,
      playerB: playerB ?? this.playerB,
      state: state ?? this.state,
      reputation: reputation ?? this.reputation,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DiplomaticRelation &&
        other.playerA == playerA &&
        other.playerB == playerB &&
        other.state == state &&
        other.reputation == reputation;
  }

  @override
  int get hashCode => Object.hash(playerA, playerB, state, reputation);

  @override
  String toString() =>
      'DiplomaticRelation($playerA <-> $playerB, state: ${state.name}, '
      'reputation: $reputation)';
}
