import '../resources/resource_inventory.dart';

/// The eight predefined regions of the continent of Aetherion, in canonical
/// order.
enum RegionId {
  imperialHeartlands('Imperial Heartlands'),
  verdantPlains('Verdant Plains'),
  ironMountains('Iron Mountains'),
  easternCoast('Eastern Coast'),
  oldwood('Oldwood'),
  southernMarches('Southern Marches'),
  northernBastion('Northern Bastion'),
  scholarsValley("Scholar's Valley");

  const RegionId(this.displayName);

  final String displayName;
}

/// The dominant terrain of a region.
enum TerrainType {
  heartland('Heartland'),
  plains('Plains'),
  mountains('Mountains'),
  coast('Coast'),
  forest('Forest'),
  marches('Marches'),
  highlands('Highlands'),
  valley('Valley');

  const TerrainType(this.displayName);

  final String displayName;
}

/// A generated region of Aetherion.
///
/// Geography and base resource yields are fixed for a given game seed. Who
/// owns the region is part of the game state, not the region itself.
class Region {
  Region({
    required this.id,
    required this.name,
    required this.terrain,
    required this.resourceYield,
  });

  final RegionId id;

  /// Display name; always matches [RegionId.displayName].
  final String name;

  final TerrainType terrain;

  /// Base output the region can produce once the economy is implemented.
  ///
  /// Only the five material resources (Grain, Timber, Iron, Stone, Luxury
  /// Goods) are populated; Crown and Influence are zero because they are not
  /// territorial yields.
  final ResourceInventory resourceYield;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Region &&
        other.id == id &&
        other.name == name &&
        other.terrain == terrain &&
        other.resourceYield == resourceYield;
  }

  @override
  int get hashCode => Object.hash(id, name, terrain, resourceYield);

  @override
  String toString() => 'Region(${id.name}, ${terrain.name})';
}
