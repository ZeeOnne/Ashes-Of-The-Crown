import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../world/region.dart';

/// The eight buildings available in the initial building catalog.
enum BuildingType {
  farm('Farm'),
  lumberCamp('Lumber Camp'),
  ironMine('Iron Mine'),
  quarry('Quarry'),
  market('Market'),
  port('Port'),
  fortress('Fortress'),
  university('University');

  const BuildingType(this.displayName);

  final String displayName;
}

/// The broad role a building plays in a domain.
enum BuildingRole {
  production('Production'),
  commerce('Commerce'),
  defence('Defence'),
  research('Research');

  const BuildingRole(this.displayName);

  final String displayName;
}

/// Prerequisites that must be met before a building level can be built.
///
/// Requirements are evaluated by the engine rules against the settlement and
/// its region; building instances never enforce rules themselves.
class BuildingRequirements {
  const BuildingRequirements({
    this.minimumDevelopmentLevel = 1,
    this.requiredBuilding,
    this.requiredBuildingLevel = 0,
    this.requiredTerrain,
  }) : assert(minimumDevelopmentLevel >= 1),
       assert(requiredBuildingLevel >= 0);

  /// Minimum settlement development level required.
  final int minimumDevelopmentLevel;

  /// Optional building that must already exist in the same settlement.
  final BuildingType? requiredBuilding;

  /// Minimum level of [requiredBuilding] when it is specified.
  final int requiredBuildingLevel;

  /// Optional terrain the settlement's region must have.
  final TerrainType? requiredTerrain;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BuildingRequirements &&
        other.minimumDevelopmentLevel == minimumDevelopmentLevel &&
        other.requiredBuilding == requiredBuilding &&
        other.requiredBuildingLevel == requiredBuildingLevel &&
        other.requiredTerrain == requiredTerrain;
  }

  @override
  int get hashCode => Object.hash(
    minimumDevelopmentLevel,
    requiredBuilding,
    requiredBuildingLevel,
    requiredTerrain,
  );

  @override
  String toString() =>
      'BuildingRequirements(minDevelopment: $minimumDevelopmentLevel, '
      'requiredBuilding: ${requiredBuilding?.name}, '
      'requiredBuildingLevel: $requiredBuildingLevel, '
      'requiredTerrain: ${requiredTerrain?.name})';
}

/// The data for one development level of a building.
///
/// [cost] is the construction cost for level 1 and the upgrade cost for later
/// levels. [production], [maintenance], and [marketIncome] are applied once
/// per economic cycle. [defence] and [researchCapacity] contribute to domain
/// statistics without active effects in this milestone.
class BuildingLevelDefinition {
  BuildingLevelDefinition({
    required this.level,
    required this.cost,
    required this.production,
    required this.maintenance,
    this.marketIncome = 0,
    this.defence = 0,
    this.researchCapacity = 0,
    this.requirements = const BuildingRequirements(),
  }) {
    if (level < 1) {
      throw ArgumentError.value(level, 'level', 'must be at least 1');
    }
    if (marketIncome < 0) {
      throw ArgumentError.value(
        marketIncome,
        'marketIncome',
        'must not be negative',
      );
    }
    if (defence < 0) {
      throw ArgumentError.value(defence, 'defence', 'must not be negative');
    }
    if (researchCapacity < 0) {
      throw ArgumentError.value(
        researchCapacity,
        'researchCapacity',
        'must not be negative',
      );
    }
  }

  /// Development level this data describes, starting at 1.
  final int level;

  /// Cost to construct this level (level 1) or upgrade into it (later levels).
  final ResourceInventory cost;

  /// Resources produced each economic cycle at this level.
  final ResourceInventory production;

  /// Resources consumed each economic cycle at this level.
  final ResourceInventory maintenance;

  /// Crowns of commercial income applied each cycle after maintenance.
  final int marketIncome;

  /// Defensive value contributed to the owning domain.
  final int defence;

  /// Research capacity reserved for future research mechanics.
  final int researchCapacity;

  /// Construction or upgrade prerequisites for this level.
  final BuildingRequirements requirements;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BuildingLevelDefinition &&
        other.level == level &&
        other.cost == cost &&
        other.production == production &&
        other.maintenance == maintenance &&
        other.marketIncome == marketIncome &&
        other.defence == defence &&
        other.researchCapacity == researchCapacity &&
        other.requirements == requirements;
  }

  @override
  int get hashCode => Object.hash(
    level,
    cost,
    production,
    maintenance,
    marketIncome,
    defence,
    researchCapacity,
    requirements,
  );
}

/// Immutable definition of one building type and all of its development levels.
class BuildingDefinition {
  BuildingDefinition({
    required this.type,
    required this.name,
    required this.description,
    required this.role,
    required List<BuildingLevelDefinition> levels,
  }) : levels = List.unmodifiable(levels) {
    if (this.levels.isEmpty) {
      throw ArgumentError.value(
        levels,
        'levels',
        'must contain at least one development level',
      );
    }
    for (var i = 0; i < this.levels.length; i++) {
      if (this.levels[i].level != i + 1) {
        throw ArgumentError(
          'Building ${type.name} levels must be sequential starting at 1.',
        );
      }
    }
  }

  final BuildingType type;

  /// Human-readable name.
  final String name;

  final String description;
  final BuildingRole role;

  /// Level data ordered from level 1 to [maxLevel].
  final List<BuildingLevelDefinition> levels;

  /// Highest development level this building can reach.
  int get maxLevel => levels.length;

  /// Level 1 data, used to construct the building.
  BuildingLevelDefinition get construction => levels.first;

  /// Convenience getter for the construction cost.
  ResourceInventory get constructionCost => construction.cost;

  /// Returns the data for [level].
  ///
  /// Throws [RangeError] when [level] is outside `1..maxLevel`.
  BuildingLevelDefinition levelDefinition(int level) {
    if (level < 1 || level > maxLevel) {
      throw RangeError.range(level, 1, maxLevel, 'level');
    }
    return levels[level - 1];
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BuildingDefinition &&
        other.type == type &&
        other.name == name &&
        other.description == description &&
        other.role == role &&
        listEquals(other.levels, levels);
  }

  @override
  int get hashCode =>
      Object.hash(type, name, description, role, Object.hashAll(levels));

  @override
  String toString() => 'BuildingDefinition(${type.name}, maxLevel $maxLevel)';
}

/// An immutable building placed inside a settlement.
///
/// [level] is the building's development level. A settlement may contain at
/// most one building of each [BuildingType]; upgrades raise [level] up to the
/// catalog maximum through `ConstructionRules`.
class Building {
  Building({required this.type, this.level = 1}) {
    if (level < 1) {
      throw ArgumentError.value(level, 'level', 'must be at least 1');
    }
  }

  final BuildingType type;

  /// Current development level, starting at 1.
  final int level;

  /// Explicit alias documenting that [level] is the building's development
  /// level.
  int get developmentLevel => level;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Building && other.type == type && other.level == level;
  }

  @override
  int get hashCode => Object.hash(type, level);

  @override
  String toString() => 'Building(${type.name}, level $level)';
}
