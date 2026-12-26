import '../game/game_state.dart';
import '../game/player_state.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../settlements/settlement.dart';
import '../buildings/building.dart';
import '../world/region.dart';
import 'army.dart';
import 'army_composition.dart';
import 'army_location.dart';
import 'military_unit.dart';
import 'military_rules.dart';
import 'military_state.dart';

class RecruitmentAssessment {
  const RecruitmentAssessment({
    required this.settlementId,
    required this.settlementName,
    required this.regionId,
    required this.fortressLevel,
    required this.limit,
    required this.recruitedThisRound,
    required this.remaining,
    required this.unitTypeId,
    required this.unitName,
    required this.unitCost,
    required this.totalCost,
    required this.canAfford,
    required this.shortfall,
    required this.eligible,
    required this.message,
  });

  final String settlementId;
  final String settlementName;
  final RegionId regionId;
  final int fortressLevel;
  final int limit;
  final int recruitedThisRound;
  final int remaining;
  final UnitTypeId unitTypeId;
  final String unitName;
  final ResourceInventory unitCost;
  final ResourceInventory totalCost;
  final bool canAfford;
  final ResourceInventory shortfall;
  final bool eligible;
  final String message;

  bool get canRecruit => eligible && remaining > 0 && canAfford;
}

class ArmyInspection {
  const ArmyInspection({
    required this.army,
    required this.location,
    required this.upkeepCrown,
    required this.attackStrength,
    required this.defenseStrength,
    required this.movement,
    required this.counts,
    required this.averageMorale,
    required this.isEmpty,
  });

  final Army army;
  final ArmyLocation? location;
  final int upkeepCrown;
  final int attackStrength;
  final int defenseStrength;
  final int movement;
  final Map<UnitTypeId, int> counts;
  final int averageMorale;
  final bool isEmpty;

  SupplyStatus get supplyStatus =>
      location?.supplyStatus ?? SupplyStatus.cutOff;
  RegionId? get regionId => location?.regionId;
  String get homeRegionId => army.homeRegionId;

  int get totalUnits => army.composition.totalUnits;
}

/// Read-only inspections used by the military UI and tests.
class MilitaryInspection {
  const MilitaryInspection._();

  static RecruitmentAssessment assessRecruitment(
    GameState state,
    String playerId,
    String settlementId,
    UnitTypeId unitTypeId,
  ) {
    final settlement = state.settlementById(settlementId);
    if (settlement == null) {
      return RecruitmentAssessment(
        settlementId: '',
        settlementName: 'Unknown settlement',
        regionId: RegionId.imperialHeartlands,
        fortressLevel: 0,
        limit: 0,
        recruitedThisRound: 0,
        remaining: 0,
        unitTypeId: UnitTypeId.infantry,
        unitName: '',
        unitCost: ResourceInventory.zero(),
        totalCost: ResourceInventory.zero(),
        canAfford: false,
        shortfall: ResourceInventory.zero(),
        eligible: false,
        message: 'Settlement does not exist.',
      );
    }
    final fortress = settlement.buildingOf(BuildingType.fortress);
    final fortressLevel = fortress?.level ?? 0;
    final limit = MilitaryRules.recruitmentLimit(settlement);
    final key = '${settlementId}#${state.round}';
    final used = state.military.recruitmentThisRound[key] ?? 0;
    final remaining = limit - used > 0 ? limit - used : 0;
    final definition = MilitaryCatalog.byId(unitTypeId);
    final player = state.playerById(playerId);
    final cost = definition.recruitmentCost;
    final total = _multiply(cost, 1);
    final canAfford = player != null && player.resources.canAfford(total);
    final owned = state.ownerIdOf(settlement.regionId) == playerId;
    final eligible = owned && fortressLevel >= 1 && remaining > 0 && canAfford;
    final message = !owned
        ? 'You do not own this settlement.'
        : fortressLevel < 1
        ? 'A level-1-or-higher Fortress is required to recruit.'
        : remaining <= 0
        ? 'The settlement recruitment limit for this round is reached.'
        : !canAfford
        ? 'Not enough resources to recruit this unit.'
        : 'Ready to recruit.';
    return RecruitmentAssessment(
      settlementId: settlement.id,
      settlementName: settlement.name,
      regionId: settlement.regionId,
      fortressLevel: fortressLevel,
      limit: limit,
      recruitedThisRound: used,
      remaining: remaining,
      unitTypeId: unitTypeId,
      unitName: definition.name,
      unitCost: cost,
      totalCost: total,
      canAfford: canAfford,
      shortfall: player?.resources.shortfall(total) ?? ResourceInventory.zero(),
      eligible: eligible,
      message: message,
    );
  }

  static ArmyInspection inspectArmy(GameState state, String armyId) {
    final army = state.military.armyById(armyId);
    if (army == null) {
      throw StateError('Army "$armyId" does not exist.');
    }
    final counts = <UnitTypeId, int>{};
    var moraleSum = 0;
    for (final unit in army.composition.units) {
      counts[unit.typeId] = (counts[unit.typeId] ?? 0) + 1;
      moraleSum += unit.morale;
    }
    return ArmyInspection(
      army: army,
      location: state.military.locationOf(armyId),
      upkeepCrown: MilitaryRules.armyUpkeep(army),
      attackStrength: army.composition.attackStrength,
      defenseStrength: army.composition.defenseStrength,
      movement: army.movement,
      counts: Map.unmodifiable(counts),
      averageMorale: army.composition.isEmpty
          ? 0
          : (moraleSum / army.composition.totalUnits).round(),
      isEmpty: army.isEmpty,
    );
  }

  static ResourceInventory _multiply(ResourceInventory cost, int quantity) {
    return ResourceInventory.fromMap({
      for (final type in ResourceType.values) type: cost[type] * quantity,
    });
  }
}
