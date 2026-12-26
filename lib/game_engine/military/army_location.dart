import '../world/region.dart';

/// Whether an army can live off the land and supported forts.
enum SupplyStatus { supplied, strained, cutOff }

/// Immutable per-turn location and supply state for one army.
///
/// [movementPointsUsed] records how much of the army's movement budget has
/// been spent this turn. [movedThisTurn] prevents a second movement phase
/// unless the engine explicitly allows one.
class ArmyLocation {
  const ArmyLocation({
    required this.armyId,
    required this.playerId,
    required this.regionId,
    this.movedThisTurn = false,
    this.movementPointsUsed = 0,
    this.supplyStatus = SupplyStatus.supplied,
  });

  final String armyId;
  final String playerId;
  final RegionId regionId;
  final bool movedThisTurn;
  final int movementPointsUsed;
  final SupplyStatus supplyStatus;

  ArmyLocation copyWith({
    RegionId? regionId,
    bool? movedThisTurn,
    int? movementPointsUsed,
    SupplyStatus? supplyStatus,
  }) => ArmyLocation(
    armyId: armyId,
    playerId: playerId,
    regionId: regionId ?? this.regionId,
    movedThisTurn: movedThisTurn ?? this.movedThisTurn,
    movementPointsUsed: movementPointsUsed ?? this.movementPointsUsed,
    supplyStatus: supplyStatus ?? this.supplyStatus,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ArmyLocation &&
        other.armyId == armyId &&
        other.playerId == playerId &&
        other.regionId == regionId &&
        other.movedThisTurn == movedThisTurn &&
        other.movementPointsUsed == movementPointsUsed &&
        other.supplyStatus == supplyStatus;
  }

  @override
  int get hashCode => Object.hash(
    armyId,
    playerId,
    regionId,
    movedThisTurn,
    movementPointsUsed,
    supplyStatus,
  );

  @override
  String toString() =>
      'ArmyLocation($armyId in ${regionId.name}, '
      '${supplyStatus.name}, moved: $movedThisTurn)';
}
