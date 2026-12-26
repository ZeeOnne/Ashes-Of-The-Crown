import 'council_of_aetherion.dart';

/// Kinds of political events recorded in the game's political history.
enum PoliticalEventType {
  legitimacyGained,
  legitimacyLost,
  claimEstablished,
  claimStrengthened,
  claimChallenged,
  claimSupported,
  claimWithdrawn,
  claimSettled,
  recognitionGranted,
  recognitionRevoked,
  estateNegotiated,
  estateSupportChanged,
  proposalCreated,
  proposalAccepted,
  proposalRejected,
  proposalWithdrawn,
  proposalExpired,
  restorationBegan,
  restorationAdvanced,
  coronationValidated,
  restorationCompleted,
}

/// A single entry in the political history of Aetherion.
class PoliticalEvent {
  const PoliticalEvent({
    required this.turn,
    required this.type,
    required this.playerA,
    this.playerB,
    this.claimId,
    this.proposalId,
    this.estateId,
    required this.description,
  });

  final int turn;
  final PoliticalEventType type;
  final String playerA;
  final String? playerB;
  final String? claimId;
  final String? proposalId;
  final EstateId? estateId;
  final String description;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalEvent &&
        other.turn == turn &&
        other.type == type &&
        other.playerA == playerA &&
        other.playerB == playerB &&
        other.claimId == claimId &&
        other.proposalId == proposalId &&
        other.estateId == estateId &&
        other.description == description;
  }

  @override
  int get hashCode => Object.hash(
      turn, type, playerA, playerB, claimId, proposalId, estateId, description);

  @override
  String toString() => 'PoliticalEvent(turn: $turn, $type: $description)';
}
