import '../buildings/building.dart';
import '../buildings/building_catalog.dart';
import '../internal/equality.dart';
import '../world/region.dart';

/// An immutable settlement placed in one region of Aetherion.
///
/// A settlement belongs to the owner of its region (ownership lives on the
/// enclosing `Territory`) and may hold at most one building of each
/// [BuildingType]. Buildings are stored in canonical [BuildingType] order.
class Settlement {
  Settlement({
    required this.id,
    required this.name,
    required this.regionId,
    List<Building> buildings = const [],
  }) : buildings = _validateBuildings(buildings) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Settlement id must not be empty.');
    }
    if (name.trim().isEmpty) {
      throw ArgumentError.value(
        name,
        'name',
        'Settlement name must not be empty.',
      );
    }
  }

  static List<Building> _validateBuildings(List<Building> buildings) {
    final seen = <BuildingType>{};
    final sorted = <Building>[];
    for (final building in buildings) {
      if (!seen.add(building.type)) {
        throw ArgumentError(
          'Settlement cannot contain more than one '
          '${building.type.displayName}.',
        );
      }
      final definition = BuildingCatalog.byType(building.type);
      if (building.level > definition.maxLevel) {
        throw ArgumentError.value(
          building.level,
          'buildings',
          '${building.type.displayName} exceeds maximum level '
              '${definition.maxLevel}.',
        );
      }
      sorted.add(building);
    }
    sorted.sort((a, b) => a.type.index.compareTo(b.type.index));
    return List.unmodifiable(sorted);
  }

  /// Stable unique identifier used by engine lookups and state updates.
  final String id;

  /// Display name.
  final String name;

  /// The region in which this settlement is placed.
  final RegionId regionId;

  /// Buildings in canonical [BuildingType] order.
  final List<Building> buildings;

  bool get hasBuildings => buildings.isNotEmpty;

  int get buildingCount => buildings.length;

  /// Returns the building of [type], or `null` when it is not built here.
  Building? buildingOf(BuildingType type) {
    for (final building in buildings) {
      if (building.type == type) return building;
    }
    return null;
  }

  bool hasBuilding(BuildingType type) => buildingOf(type) != null;

  /// Development level of [type] in this settlement, or `0` if absent.
  int levelOf(BuildingType type) => buildingOf(type)?.level ?? 0;

  /// Sum of all building development levels.
  int get buildingLevels {
    var total = 0;
    for (final building in buildings) {
      total += building.level;
    }
    return total;
  }

  /// Settlement development level: 1 plus the combined levels of every
  /// building present. An empty settlement is level 1; a settlement with a
  /// single level-1 Farm is level 2.
  int get developmentLevel => 1 + buildingLevels;

  /// Cumulative catalog value of every construction and upgrade paid for the
  /// buildings currently standing in this settlement.
  int get assetValue {
    var total = 0;
    for (final building in buildings) {
      total += BuildingCatalog.investedValue(building);
    }
    return total;
  }

  /// Returns a copy with a replaced building list.
  Settlement withBuildings(List<Building> buildings) =>
      copyWith(buildings: buildings);

  /// Returns a copy with the given fields replaced.
  Settlement copyWith({String? name, List<Building>? buildings}) => Settlement(
    id: id,
    name: name ?? this.name,
    regionId: regionId,
    buildings: buildings ?? this.buildings,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Settlement &&
        other.id == id &&
        other.name == name &&
        other.regionId == regionId &&
        listEquals(other.buildings, buildings);
  }

  @override
  int get hashCode =>
      Object.hash(id, name, regionId, Object.hashAll(buildings));

  @override
  String toString() =>
      'Settlement($id, $name, ${regionId.name}, '
      'buildings: $buildingCount, development: $developmentLevel)';
}
