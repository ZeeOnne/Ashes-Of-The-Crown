import '../internal/equality.dart';
import '../world/region.dart';
import 'tactical_battle.dart';

enum WarObjective { captureRegion, defeatArmy }

enum WarStatus { active, pendingPeace, ended }

class PeaceOffer {
  const PeaceOffer({
    required this.id,
    required this.warId,
    required this.fromPlayerId,
    required this.toPlayerId,
    required this.createdTurn,
    this.expirationTurn,
  });

  final String id;
  final String warId;
  final String fromPlayerId;
  final String toPlayerId;
  final int createdTurn;
  final int? expirationTurn;

  bool isExpiredAt(int turn) =>
      expirationTurn != null && turn > expirationTurn!;
}

class WarEngagement {
  const WarEngagement({
    required this.number,
    required this.battleId,
    required this.regionId,
    required this.attackerArmyId,
    required this.defenderArmyId,
    required this.result,
    required this.turn,
  });

  final int number;
  final String battleId;
  final regionId;
  final String attackerArmyId;
  final String defenderArmyId;
  final BattleResult result;
  final int turn;
}

class WarLogEntry {
  const WarLogEntry({
    required this.turn,
    required this.type,
    required this.description,
  });

  final int turn;
  final String type;
  final String description;
}

/// An active or resolved war between two rulers over one region.
///
/// A war is a sequence of up to three engagements. Each engagement records
/// its deterministic battle result and persists casualties in the armies. The
/// war does not end after a single engagement; status and the engagement count
/// drive progression, and either side may propose peace at any time.
class War {
  const War({
    required this.id,
    required this.attackerId,
    required this.defenderId,
    required this.regionId,
    required this.objective,
    required this.status,
    required this.startedTurn,
    required this.engagements,
    required this.history,
    this.lastEngagementTurn,
    this.attackerWins = 0,
    this.defenderWins = 0,
    this.pendingPeace,
    this.endedTurn,
    this.endedReason,
  });

  final String id;
  final String attackerId;
  final String defenderId;
  final RegionId regionId;
  final WarObjective objective;
  final WarStatus status;
  final int startedTurn;
  final List<WarEngagement> engagements;
  final List<WarLogEntry> history;
  final int? lastEngagementTurn;
  final int attackerWins;
  final int defenderWins;
  final PeaceOffer? pendingPeace;
  final int? endedTurn;
  final String? endedReason;

  bool get isActive => status == WarStatus.active;
  bool get isPendingPeace => status == WarStatus.pendingPeace;
  bool get isEnded => status == WarStatus.ended;

  int get engagementCount => engagements.length;

  WarEngagement? get lastEngagement =>
      engagements.isEmpty ? null : engagements.last;

  War copyWith({
    WarStatus? status,
    List<WarEngagement>? engagements,
    List<WarLogEntry>? history,
    int? lastEngagementTurn,
    int? attackerWins,
    int? defenderWins,
    PeaceOffer? pendingPeace,
    int? endedTurn,
    String? endedReason,
  }) => War(
    id: id,
    attackerId: attackerId,
    defenderId: defenderId,
    regionId: regionId,
    objective: objective,
    status: status ?? this.status,
    startedTurn: startedTurn,
    engagements: engagements ?? this.engagements,
    history: history ?? this.history,
    lastEngagementTurn: lastEngagementTurn ?? this.lastEngagementTurn,
    attackerWins: attackerWins ?? this.attackerWins,
    defenderWins: defenderWins ?? this.defenderWins,
    pendingPeace: pendingPeace ?? this.pendingPeace,
    endedTurn: endedTurn ?? this.endedTurn,
    endedReason: endedReason ?? this.endedReason,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is War &&
        other.id == id &&
        other.attackerId == attackerId &&
        other.defenderId == defenderId &&
        other.regionId == regionId &&
        other.objective == objective &&
        other.status == status &&
        other.startedTurn == startedTurn &&
        listEquals(other.engagements, engagements) &&
        listEquals(other.history, history) &&
        other.lastEngagementTurn == lastEngagementTurn &&
        other.attackerWins == attackerWins &&
        other.defenderWins == defenderWins &&
        other.pendingPeace == pendingPeace &&
        other.endedTurn == endedTurn &&
        other.endedReason == endedReason;
  }

  @override
  int get hashCode => Object.hash(
    id,
    attackerId,
    defenderId,
    regionId,
    objective,
    status,
    startedTurn,
    Object.hashAll(engagements),
    Object.hashAll(history),
    lastEngagementTurn,
    attackerWins,
    defenderWins,
    pendingPeace,
    endedTurn,
    endedReason,
  );

  @override
  String toString() =>
      'War($id, $attackerId vs $defenderId, '
      '${engagements.length} engagements)';
}
