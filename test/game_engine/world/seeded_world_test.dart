import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expectedRegionNames = [
    'Imperial Heartlands',
    'Verdant Plains',
    'Iron Mountains',
    'Eastern Coast',
    'Oldwood',
    'Southern Marches',
    'Northern Bastion',
    "Scholar's Valley",
  ];

  group('Aetherion world', () {
    test('uses Aetherion and the eight predefined regions in order', () {
      final world = WorldGenerator.generate(1234);

      expect(World.continentName, 'Aetherion');
      expect(world.regions, hasLength(8));
      expect(world.regions.map((region) => region.id), RegionId.values);
      expect(world.regions.map((region) => region.name), expectedRegionNames);
      expect(RegionId.values.map((id) => id.displayName), expectedRegionNames);
    });

    test('assigns the established terrain to each region', () {
      final world = WorldGenerator.generate(1234);
      const expectedTerrains = {
        RegionId.imperialHeartlands: TerrainType.heartland,
        RegionId.verdantPlains: TerrainType.plains,
        RegionId.ironMountains: TerrainType.mountains,
        RegionId.easternCoast: TerrainType.coast,
        RegionId.oldwood: TerrainType.forest,
        RegionId.southernMarches: TerrainType.marches,
        RegionId.northernBastion: TerrainType.highlands,
        RegionId.scholarsValley: TerrainType.valley,
      };

      for (final entry in expectedTerrains.entries) {
        final region = world.regionById(entry.key);
        expect(region.terrain, entry.value);
      }
    });

    test('generates material yields with zero Crown and Influence', () {
      final world = WorldGenerator.generate(42);

      for (final region in world.regions) {
        final yields = region.resourceYield;
        expect(yields.crown, 0);
        expect(yields.influence, 0);
        for (final type in [
          ResourceType.grain,
          ResourceType.timber,
          ResourceType.iron,
          ResourceType.stone,
          ResourceType.luxuryGoods,
        ]) {
          expect(yields[type], greaterThan(0));
        }
        expect(yields.totalEconomicValue, greaterThan(0));
      }
    });

    test('reflects regional specialisations in generated ranges', () {
      for (var seed = 0; seed < 20; seed++) {
        final world = WorldGenerator.generate(seed);
        expect(
          world.regionById(RegionId.verdantPlains).resourceYield.grain,
          greaterThanOrEqualTo(14),
        );
        expect(
          world.regionById(RegionId.ironMountains).resourceYield.iron,
          greaterThanOrEqualTo(14),
        );
        expect(
          world.regionById(RegionId.oldwood).resourceYield.timber,
          greaterThanOrEqualTo(14),
        );
        expect(
          world.regionById(RegionId.easternCoast).resourceYield.luxuryGoods,
          greaterThanOrEqualTo(6),
        );
      }
    });

    test('same seed produces an identical world', () {
      final first = WorldGenerator.generate(2026);
      final second = WorldGenerator.generate(2026);

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first.regions, second.regions);
      expect(first.seed, 2026);
    });

    test('different seeds produce different worlds', () {
      final worlds = [
        for (var seed = 0; seed < 20; seed++) WorldGenerator.generate(seed),
      ];

      final distinct = worlds.toSet();
      expect(distinct.length, greaterThan(1));
      expect(worlds[0], isNot(worlds[1]));
    });

    test('supports zero and negative seeds deterministically', () {
      for (final seed in [0, -1, -999999]) {
        final first = WorldGenerator.generate(seed);
        final second = WorldGenerator.generate(seed);

        expect(first.seed, seed);
        expect(first, second);
        expect(first.regions, hasLength(8));
      }
    });

    test('rejects malformed worlds', () {
      final world = WorldGenerator.generate(1);
      expect(
        () => World(seed: 1, regions: world.regions.take(7).toList()),
        throwsArgumentError,
      );
      expect(
        () => World(
          seed: 1,
          regions: [...world.regions.take(7), world.regions.first],
        ),
        throwsArgumentError,
      );
      expect(
        () => World(
          seed: 1,
          regions: [...world.regions.take(7), world.regions[1]],
        ),
        throwsArgumentError,
      );
    });
  });
}
