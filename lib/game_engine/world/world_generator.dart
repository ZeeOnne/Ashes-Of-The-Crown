import '../random/seeded_random.dart';
import '../resources/resource_inventory.dart';
import 'region.dart';
import 'world.dart';

/// Generates the initial world of Aetherion from a seed.
///
/// The continent's regions and terrain are fixed; only each region's base
/// resource yields are rolled, using a dedicated deterministic random stream.
/// The same seed therefore always produces an identical world, and the world
/// is independent of player count, factions, and difficulty.
class WorldGenerator {
  const WorldGenerator._();

  static const List<_RegionTemplate> _templates = [
    _RegionTemplate(
      id: RegionId.imperialHeartlands,
      terrain: TerrainType.heartland,
      grain: _Range(8, 12),
      timber: _Range(4, 7),
      iron: _Range(3, 6),
      stone: _Range(5, 8),
      luxuryGoods: _Range(3, 6),
    ),
    _RegionTemplate(
      id: RegionId.verdantPlains,
      terrain: TerrainType.plains,
      grain: _Range(14, 20),
      timber: _Range(4, 7),
      iron: _Range(2, 4),
      stone: _Range(3, 5),
      luxuryGoods: _Range(1, 3),
    ),
    _RegionTemplate(
      id: RegionId.ironMountains,
      terrain: TerrainType.mountains,
      grain: _Range(3, 5),
      timber: _Range(4, 7),
      iron: _Range(14, 20),
      stone: _Range(10, 14),
      luxuryGoods: _Range(1, 3),
    ),
    _RegionTemplate(
      id: RegionId.easternCoast,
      terrain: TerrainType.coast,
      grain: _Range(6, 9),
      timber: _Range(5, 8),
      iron: _Range(3, 5),
      stone: _Range(4, 7),
      luxuryGoods: _Range(6, 10),
    ),
    _RegionTemplate(
      id: RegionId.oldwood,
      terrain: TerrainType.forest,
      grain: _Range(5, 8),
      timber: _Range(14, 20),
      iron: _Range(2, 4),
      stone: _Range(3, 6),
      luxuryGoods: _Range(2, 4),
    ),
    _RegionTemplate(
      id: RegionId.southernMarches,
      terrain: TerrainType.marches,
      grain: _Range(9, 13),
      timber: _Range(5, 8),
      iron: _Range(4, 6),
      stone: _Range(5, 8),
      luxuryGoods: _Range(2, 4),
    ),
    _RegionTemplate(
      id: RegionId.northernBastion,
      terrain: TerrainType.highlands,
      grain: _Range(4, 7),
      timber: _Range(6, 9),
      iron: _Range(8, 12),
      stone: _Range(10, 15),
      luxuryGoods: _Range(1, 3),
    ),
    _RegionTemplate(
      id: RegionId.scholarsValley,
      terrain: TerrainType.valley,
      grain: _Range(6, 9),
      timber: _Range(5, 8),
      iron: _Range(3, 5),
      stone: _Range(5, 8),
      luxuryGoods: _Range(4, 7),
    ),
  ];

  /// Generates the initial world for [seed].
  static World generate(int seed) {
    final random = SeededRandom(seed);
    final regions = <Region>[];
    for (final template in _templates) {
      regions.add(
        Region(
          id: template.id,
          name: template.id.displayName,
          terrain: template.terrain,
          resourceYield: ResourceInventory(
            crown: 0,
            grain: template.grain.roll(random),
            timber: template.timber.roll(random),
            iron: template.iron.roll(random),
            stone: template.stone.roll(random),
            luxuryGoods: template.luxuryGoods.roll(random),
            influence: 0,
          ),
        ),
      );
    }
    return World(seed: seed, regions: regions);
  }
}

class _RegionTemplate {
  const _RegionTemplate({
    required this.id,
    required this.terrain,
    required this.grain,
    required this.timber,
    required this.iron,
    required this.stone,
    required this.luxuryGoods,
  });

  final RegionId id;
  final TerrainType terrain;
  final _Range grain;
  final _Range timber;
  final _Range iron;
  final _Range stone;
  final _Range luxuryGoods;
}

class _Range {
  const _Range(this.min, this.max);

  final int min;
  final int max;

  int roll(SeededRandom random) => min + random.nextInt(max - min + 1);
}
