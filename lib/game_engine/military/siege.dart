import '../internal/equality.dart';
import '../world/region.dart';

enum SiegeStatus { active, surrendered, captured, abandoned }

class SiegeLogEntry {
  const SiegeLogEntry({
    required this.turn,
    required this.type,
    required this.description,
  });

  final int turn;
  final String type;
  final String description;
}

/// A siege of a fortified settlement.
///
/// A siege records supplies, fortification, progress and both sides' forces.
/// It does not change settlement ownership until it is resolved as captured or
/// surrendered; initiating a siege never transfers a region.
class Siege {
  const Siege({
    required this.id,
    required this.attackerId,
    required this.defenderId,
    required this.settlementId,
    required this.regionId,
    required this.attackerArmyId,
    required this.defenderArmyId,
    required this.progress,
    required this.attackerSupplies,
    required this.defenderSupplies,
    required this.fortificationLevel,
    required this.turnStarted,
    required this.status,
    required this.history,
  });

  final String id;
  final String attackerId;
  final String defenderId;
  final String settlementId;
  final RegionId regionId;
  final String? attackerArmyId;
  final String? defenderArmyId;
  final int progress;
  final int attackerSupplies;
  final int defenderSupplies;
  final int fortificationLevel;
  final int turnStarted;
  final SiegeStatus status;
  final List<SiegeLogEntry> history;

  bool get isActive => status == SiegeStatus.active;

  Siege copyWith({
    int? progress,
    int? attackerSupplies,
    int? defenderSupplies,
    int? fortificationLevel,
    SiegeStatus? status,
    List<SiegeLogEntry>? history,
    String? attackerArmyId,
    String? defenderArmyId,
  }) => Siege(
    id: id,
    attackerId: attackerId,
    defenderId: defenderId,
    settlementId: settlementId,
    regionId: regionId,
    attackerArmyId: attackerArmyId ?? this.attackerArmyId,
    defenderArmyId: defenderArmyId ?? this.defenderArmyId,
    progress: progress ?? this.progress,
    attackerSupplies: attackerSupplies ?? this.attackerSupplies,
    defenderSupplies: defenderSupplies ?? this.defenderSupplies,
    fortificationLevel: fortificationLevel ?? this.fortificationLevel,
    turnStarted: turnStarted,
    status: status ?? this.status,
    history: history ?? this.history,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Siege &&
        other.id == id &&
        other.attackerId == attackerId &&
        other.defenderId == defenderId &&
        other.settlementId == settlementId &&
        other.regionId == regionId &&
        other.attackerArmyId == attackerArmyId &&
        other.defenderArmyId == defenderArmyId &&
        other.progress == progress &&
        other.attackerSupplies == attackerSupplies &&
        other.defenderSupplies == defenderSupplies &&
        other.fortificationLevel == fortificationLevel &&
        other.turnStarted == turnStarted &&
        other.status == status &&
        listEquals(other.history, history);
  }

  @override
  int get hashCode => Object.hash(
    id,
    attackerId,
    defenderId,
    settlementId,
    regionId,
    attackerArmyId,
    defenderArmyId,
    progress,
    attackerSupplies,
    defenderSupplies,
    fortificationLevel,
    turnStarted,
    status,
    Object.hashAll(history),
  );

  @override
  String toString() =>
      'Siege($id at $settlementId, progress $progress, $status)';
}
