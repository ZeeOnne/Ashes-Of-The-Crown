import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void main() {
  group('BuildingCatalog', () {
    test('defines all eight buildings in canonical order with roles', () {
      expect(BuildingCatalog.all.map((definition) => definition.type), [
        BuildingType.farm,
        BuildingType.lumberCamp,
        BuildingType.ironMine,
        BuildingType.quarry,
        BuildingType.market,
        BuildingType.port,
        BuildingType.fortress,
        BuildingType.university,
      ]);
      expect(BuildingCatalog.all.map((definition) => definition.name), [
        'Farm',
        'Lumber Camp',
        'Iron Mine',
        'Quarry',
        'Market',
        'Port',
        'Fortress',
        'University',
      ]);
      expect(BuildingCatalog.all.map((definition) => definition.role), [
        BuildingRole.production,
        BuildingRole.production,
        BuildingRole.production,
        BuildingRole.production,
        BuildingRole.commerce,
        BuildingRole.commerce,
        BuildingRole.defence,
        BuildingRole.research,
      ]);
      expect(BuildingType.values.map((type) => type.displayName), [
        'Farm',
        'Lumber Camp',
        'Iron Mine',
        'Quarry',
        'Market',
        'Port',
        'Fortress',
        'University',
      ]);

      for (final type in BuildingType.values) {
        final definition = BuildingCatalog.byType(type);
        expect(definition.type, type);
        expect(definition.name, isNotEmpty);
        expect(definition.description, isNotEmpty);
        expect(definition.maxLevel, 3);
        expect(definition.levels.map((level) => level.level), [1, 2, 3]);
      }
    });

    test('every level has a positive cost and maintenance and valid data', () {
      for (final definition in BuildingCatalog.all) {
        for (final level in definition.levels) {
          expect(
            level.cost.totalUnits,
            greaterThan(0),
            reason: '${definition.name} L${level.level} needs a cost',
          );
          expect(level.cost.crown, greaterThan(0));
          expect(
            level.maintenance.totalUnits,
            greaterThan(0),
            reason: '${definition.name} L${level.level} needs maintenance',
          );
          expect(
            level.requirements.minimumDevelopmentLevel,
            greaterThanOrEqualTo(1),
          );
          for (final type in ResourceType.values) {
            expect(level.cost[type], greaterThanOrEqualTo(0));
            expect(level.production[type], greaterThanOrEqualTo(0));
            expect(level.maintenance[type], greaterThanOrEqualTo(0));
          }
        }
        expect(definition.constructionCost, definition.levels.first.cost);
        expect(() => definition.levelDefinition(0), throwsRangeError);
        expect(
          () => definition.levelDefinition(definition.maxLevel + 1),
          throwsRangeError,
        );
      }
    });

    test('production buildings output their signature resource', () {
      const expectedProduction = {
        BuildingType.farm: ResourceType.grain,
        BuildingType.lumberCamp: ResourceType.timber,
        BuildingType.ironMine: ResourceType.iron,
        BuildingType.quarry: ResourceType.stone,
      };
      for (final entry in expectedProduction.entries) {
        final definition = BuildingCatalog.byType(entry.key);
        var previousOutput = 0;
        for (final level in definition.levels) {
          final output = level.production[entry.value];
          expect(
            output,
            greaterThan(previousOutput),
            reason: '${definition.name} L${level.level} should produce more',
          );
          expect(level.production.totalUnits, output);
          expect(level.marketIncome, 0);
          expect(level.defence, 0);
          expect(level.researchCapacity, 0);
          previousOutput = output;
        }
      }
    });

    test('commerce buildings produce no goods and yield Crown income', () {
      for (final type in [BuildingType.market, BuildingType.port]) {
        final definition = BuildingCatalog.byType(type);
        var previousIncome = 0;
        for (final level in definition.levels) {
          expect(level.production, ResourceInventory.zero());
          expect(level.marketIncome, greaterThan(previousIncome));
          expect(level.defence, 0);
          expect(level.researchCapacity, 0);
          previousIncome = level.marketIncome;
        }
      }
    });

    test(
      'Fortress provides defence and University provides research capacity',
      () {
        final fortress = BuildingCatalog.byType(BuildingType.fortress);
        var previousDefence = 0;
        for (final level in fortress.levels) {
          expect(level.production, ResourceInventory.zero());
          expect(level.marketIncome, 0);
          expect(level.researchCapacity, 0);
          expect(level.defence, greaterThan(previousDefence));
          expect(level.maintenance.crown, greaterThan(0));
          previousDefence = level.defence;
        }

        final university = BuildingCatalog.byType(BuildingType.university);
        var previousResearch = 0;
        for (final level in university.levels) {
          expect(level.production, ResourceInventory.zero());
          expect(level.marketIncome, 0);
          expect(level.defence, 0);
          expect(level.researchCapacity, greaterThan(previousResearch));
          expect(level.maintenance.crown, greaterThan(0));
          previousResearch = level.researchCapacity;
        }
      },
    );

    test('maintenance and upgrade requirements rise with development', () {
      for (final definition in BuildingCatalog.all) {
        var previousMaintenance = 0;
        var previousRequirement = 0;
        for (final level in definition.levels) {
          expect(level.maintenance.crown, greaterThan(previousMaintenance));
          expect(
            level.requirements.minimumDevelopmentLevel,
            greaterThan(previousRequirement),
          );
          previousMaintenance = level.maintenance.crown;
          previousRequirement = level.requirements.minimumDevelopmentLevel;
        }
      }

      final port = BuildingCatalog.byType(BuildingType.port);
      for (final level in port.levels) {
        expect(level.requirements.requiredTerrain, TerrainType.coast);
      }
      expect(port.levels[0].requirements.requiredBuilding, isNull);
      expect(port.levels[1].requirements.requiredBuilding, BuildingType.market);
      expect(port.levels[1].requirements.requiredBuildingLevel, 1);
      expect(port.levels[2].requirements.requiredBuilding, BuildingType.market);
      expect(port.levels[2].requirements.requiredBuildingLevel, 2);
    });

    test('catalog helpers expose building level data', () {
      final farm = Building(type: BuildingType.farm, level: 2);
      expect(BuildingCatalog.levelOf(farm).level, 2);
      expect(BuildingCatalog.productionOf(farm), inventory(grain: 10));
      expect(BuildingCatalog.maintenanceOf(farm), inventory(crown: 3));
      expect(BuildingCatalog.marketIncomeOf(farm), 0);
      expect(BuildingCatalog.defenceOf(farm), 0);
      expect(BuildingCatalog.researchCapacityOf(farm), 0);
      expect(BuildingCatalog.productionOf(farm), inventory(grain: 10));

      final market = Building(type: BuildingType.market);
      expect(BuildingCatalog.marketIncomeOf(market), 8);

      final port = Building(type: BuildingType.port, level: 2);
      expect(BuildingCatalog.marketIncomeOf(port), 16);

      final fortress = Building(type: BuildingType.fortress, level: 3);
      expect(BuildingCatalog.defenceOf(fortress), 22);

      final university = Building(type: BuildingType.university, level: 2);
      expect(BuildingCatalog.researchCapacityOf(university), 6);
    });

    test('investedValue accumulates construction and upgrade costs', () {
      expect(
        BuildingCatalog.investedValue(Building(type: BuildingType.farm)),
        40,
      );
      expect(
        BuildingCatalog.investedValue(
          Building(type: BuildingType.farm, level: 2),
        ),
        110,
      );
      expect(
        BuildingCatalog.investedValue(
          Building(type: BuildingType.farm, level: 3),
        ),
        215,
      );
      expect(
        BuildingCatalog.investedValue(Building(type: BuildingType.market)),
        90,
      );
    });

    test(
      'Building validates level, supports alias, equality, and hashCode',
      () {
        final building = Building(type: BuildingType.farm, level: 2);
        expect(building.level, 2);
        expect(building.developmentLevel, 2);
        expect(building, Building(type: BuildingType.farm, level: 2));
        expect(
          building.hashCode,
          Building(type: BuildingType.farm, level: 2).hashCode,
        );
        expect(building, isNot(Building(type: BuildingType.farm)));
        expect(
          building,
          isNot(Building(type: BuildingType.ironMine, level: 2)),
        );
        expect(
          () => Building(type: BuildingType.farm, level: 0),
          throwsArgumentError,
        );
        expect(
          () => Building(type: BuildingType.farm, level: -1),
          throwsArgumentError,
        );

        final definition = BuildingCatalog.byType(BuildingType.farm);
        expect(definition, BuildingCatalog.byType(BuildingType.farm));
        expect(
          definition.hashCode,
          BuildingCatalog.byType(BuildingType.farm).hashCode,
        );
        expect(
          definition,
          isNot(BuildingCatalog.byType(BuildingType.ironMine)),
        );
      },
    );
  });
}
