/// Kind of recorded diplomatic event.
enum DiplomaticEventType {
  proposalSent,
  proposalAccepted,
  proposalRejected,
  proposalWithdrawn,
  proposalExpired,
  treatyActivated,
  treatyExpired,
  treatyTerminated,
  treatyViolated,
  obligationFailed,
  tributePaid,
  tradeExecuted,
  vassalRebelled,
}

/// A historical diplomatic event, recorded deterministically during turn
/// resolution. Events are append-only and never removed.
class DiplomaticEvent {
  const DiplomaticEvent({
    required this.turn,
    required this.type,
    required this.playerA,
    required this.playerB,
    this.treatyId,
    this.proposalId,
    required this.description,
  });

  /// Turn on which the event occurred.
  final int turn;

  /// Kind of event.
  final DiplomaticEventType type;

  /// First involved player (smaller id when a pair).
  final String playerA;

  /// Second involved player.
  final String playerB;

  /// Related treaty, if any.
  final String? treatyId;

  /// Related proposal, if any.
  final String? proposalId;

  /// Human-readable description of what happened.
  final String description;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DiplomaticEvent &&
        other.turn == turn &&
        other.type == type &&
        other.playerA == playerA &&
        other.playerB == playerB &&
        other.treatyId == treatyId &&
        other.proposalId == proposalId &&
        other.description == description;
  }

  @override
  int get hashCode => Object.hash(
    turn,
    type,
    playerA,
    playerB,
    treatyId,
    proposalId,
    description,
  );

  @override
  String toString() =>
      'DiplomaticEvent(turn: $turn, ${type.name}, $playerA <-> $playerB: '
      '$description)';
}
