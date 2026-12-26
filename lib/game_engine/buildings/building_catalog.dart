import '../resources/resource_inventory.dart';
import '../world/region.dart';
import 'building.dart';

ResourceInventory _inv({
  int crown = 0,
  int grain = 0,
  int timber = 0,
  int iron = 0,
  int stone = 0,
  int luxuryGoods = 0,
  int influence = 0,
}) => ResourceInventory(
  crown: crown,
  grain: grain,
  timber: timber,
  iron: iron,
  stone: stone,
  luxuryGoods: luxuryGoods,
  influence: influence,
);

/// Central catalog of every building and its per-level economy data.
///
/// All construction costs, production, maintenance, commercial income,
/// defence, research capacity, development levels, and requirements live
/// here as data. Rules read this catalog; player and settlement models do
/// not hardcode building numbers.
class BuildingCatalog {
  const BuildingCatalog._();

  static final ResourceInventory _zero = ResourceInventory.zero();

  static final List<BuildingDefinition> all = List.unmodifiable([
    BuildingDefinition(
      type: BuildingType.farm,
      name: 'Farm',
      description:
          'Tilled fields and granaries that feed a settlement and its '
          'levies with Grain.',
      role: BuildingRole.production,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 20, timber: 10),
          production: _inv(grain: 6),
          maintenance: _inv(crown: 2),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 30, timber: 15, stone: 5),
          production: _inv(grain: 10),
          maintenance: _inv(crown: 3),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 3),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 45, timber: 20, stone: 10),
          production: _inv(grain: 15),
          maintenance: _inv(crown: 4),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 6),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.lumberCamp,
      name: 'Lumber Camp',
      description:
          'Foresters and saw pits that harvest Timber from woodland and '
          'hills.',
      role: BuildingRole.production,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 20, stone: 5),
          production: _inv(timber: 5),
          maintenance: _inv(crown: 2),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 25, iron: 5, stone: 10),
          production: _inv(timber: 8),
          maintenance: _inv(crown: 3),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 3),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 40, iron: 10, stone: 15),
          production: _inv(timber: 12),
          maintenance: _inv(crown: 4),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 6),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.ironMine,
      name: 'Iron Mine',
      description:
          'Deep shafts and smelting pits that raise Iron from the earth.',
      role: BuildingRole.production,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 25, timber: 15),
          production: _inv(iron: 4),
          maintenance: _inv(crown: 3),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 35, timber: 20, stone: 10),
          production: _inv(iron: 7),
          maintenance: _inv(crown: 4),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 3),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 50, timber: 25, stone: 15),
          production: _inv(iron: 10),
          maintenance: _inv(crown: 6),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 6),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.quarry,
      name: 'Quarry',
      description:
          'Cut-stone pits and mason yards that supply Stone for every '
          'fortification and civic work.',
      role: BuildingRole.production,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 25, timber: 15),
          production: _inv(stone: 5),
          maintenance: _inv(crown: 3),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 35, timber: 20),
          production: _inv(stone: 8),
          maintenance: _inv(crown: 4),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 3),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 50, timber: 25, iron: 10),
          production: _inv(stone: 12),
          maintenance: _inv(crown: 6),
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 6),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.market,
      name: 'Market',
      description:
          'A chartered marketplace where goods change hands and tolls, '
          'stalls, and charters yield Crown income.',
      role: BuildingRole.commerce,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 30, timber: 20, stone: 10),
          production: _zero,
          maintenance: _inv(crown: 2),
          marketIncome: 8,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 2),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 45, timber: 25, stone: 15, luxuryGoods: 5),
          production: _zero,
          maintenance: _inv(crown: 4),
          marketIncome: 14,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 4),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 70, timber: 35, stone: 25, luxuryGoods: 10),
          production: _zero,
          maintenance: _inv(crown: 6),
          marketIncome: 22,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 7),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.port,
      name: 'Port',
      description:
          'Harbor quays and customs houses on a coast, turning maritime '
          'commerce into Crown income.',
      role: BuildingRole.commerce,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 40, timber: 30, stone: 15),
          production: _zero,
          maintenance: _inv(crown: 3),
          marketIncome: 10,
          requirements: const BuildingRequirements(
            minimumDevelopmentLevel: 4,
            requiredTerrain: TerrainType.coast,
          ),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 60, timber: 40, stone: 20, luxuryGoods: 5),
          production: _zero,
          maintenance: _inv(crown: 5),
          marketIncome: 16,
          requirements: const BuildingRequirements(
            minimumDevelopmentLevel: 6,
            requiredBuilding: BuildingType.market,
            requiredBuildingLevel: 1,
            requiredTerrain: TerrainType.coast,
          ),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 90, timber: 50, stone: 30, luxuryGoods: 10),
          production: _zero,
          maintenance: _inv(crown: 7),
          marketIncome: 24,
          requirements: const BuildingRequirements(
            minimumDevelopmentLevel: 8,
            requiredBuilding: BuildingType.market,
            requiredBuildingLevel: 2,
            requiredTerrain: TerrainType.coast,
          ),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.fortress,
      name: 'Fortress',
      description:
          'Curtain walls, towers, and a garrison that strengthen the '
          'territorial defence of the owning domain.',
      role: BuildingRole.defence,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 35, timber: 10, stone: 25),
          production: _zero,
          maintenance: _inv(crown: 4),
          defence: 8,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 2),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 55, timber: 15, iron: 10, stone: 35),
          production: _zero,
          maintenance: _inv(crown: 6),
          defence: 14,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 4),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 80, timber: 20, iron: 15, stone: 50),
          production: _zero,
          maintenance: _inv(crown: 8),
          defence: 22,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 7),
        ),
      ],
    ),
    BuildingDefinition(
      type: BuildingType.university,
      name: 'University',
      description:
          'Halls of learning whose scholars build research capacity for '
          'future research mechanics.',
      role: BuildingRole.research,
      levels: [
        BuildingLevelDefinition(
          level: 1,
          cost: _inv(crown: 40, stone: 20, luxuryGoods: 5),
          production: _zero,
          maintenance: _inv(crown: 4),
          researchCapacity: 3,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 3),
        ),
        BuildingLevelDefinition(
          level: 2,
          cost: _inv(crown: 60, stone: 30, luxuryGoods: 10),
          production: _zero,
          maintenance: _inv(crown: 6),
          researchCapacity: 6,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 5),
        ),
        BuildingLevelDefinition(
          level: 3,
          cost: _inv(crown: 85, iron: 10, stone: 40, luxuryGoods: 15),
          production: _zero,
          maintenance: _inv(crown: 8),
          researchCapacity: 10,
          requirements: const BuildingRequirements(minimumDevelopmentLevel: 8),
        ),
      ],
    ),
  ]);

  static final Map<BuildingType, BuildingDefinition> _byType = {
    for (final definition in all) definition.type: definition,
  };

  /// Returns the catalog definition for [type].
  static BuildingDefinition byType(BuildingType type) => _byType[type]!;

  /// Returns the level data for [building].
  static BuildingLevelDefinition levelOf(Building building) =>
      byType(building.type).levelDefinition(building.level);

  /// Resources [building] produces per economic cycle.
  static ResourceInventory productionOf(Building building) =>
      levelOf(building).production;

  /// Resources [building] consumes per economic cycle.
  static ResourceInventory maintenanceOf(Building building) =>
      levelOf(building).maintenance;

  /// Crowns of market income [building] generates per economic cycle.
  static int marketIncomeOf(Building building) =>
      levelOf(building).marketIncome;

  /// Defensive value [building] contributes at its current level.
  static int defenceOf(Building building) => levelOf(building).defence;

  /// Research capacity [building] contributes at its current level.
  static int researchCapacityOf(Building building) =>
      levelOf(building).researchCapacity;

  /// Cumulative Crown value of every construction and upgrade cost paid to
  /// reach [building]'s current level, using resource unit values.
  static int investedValue(Building building) {
    final definition = byType(building.type);
    var total = 0;
    for (var level = 1; level <= building.level; level++) {
      total += definition.levelDefinition(level).cost.totalEconomicValue;
    }
    return total;
  }
}
