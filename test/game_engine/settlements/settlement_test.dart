import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Settlement', () {
    test('stores placement, buildings, and derived development values', () {
      final settlement = Settlement(
        id: 'alpha',
        name: 'Alpha Seat',
        regionId: RegionId.verdantPlains,
        buildings: [
          Building(type: BuildingType.lumberCamp),
          Building(type: BuildingType.farm, level: 2),
        ],
      );

      expect(settlement.id, 'alpha');
      expect(settlement.name, 'Alpha Seat');
      expect(settlement.regionId, RegionId.verdantPlains);
      expect(settlement.hasBuildings, isTrue);
      expect(settlement.buildingCount, 2);
      expect(settlement.buildings.map((building) => building.type), [
        BuildingType.farm,
        BuildingType.lumberCamp,
      ]);
      expect(settlement.hasBuilding(BuildingType.farm), isTrue);
      expect(settlement.hasBuilding(BuildingType.market), isFalse);
      expect(settlement.buildingOf(BuildingType.farm)?.level, 2);
      expect(settlement.buildingOf(BuildingType.market), isNull);
      expect(settlement.levelOf(BuildingType.farm), 2);
      expect(settlement.levelOf(BuildingType.lumberCamp), 1);
      expect(settlement.levelOf(BuildingType.market), 0);
      expect(settlement.buildingLevels, 3);
      expect(settlement.developmentLevel, 4);
      expect(
        settlement.assetValue,
        BuildingCatalog.investedValue(
              Building(type: BuildingType.farm, level: 2),
            ) +
            BuildingCatalog.investedValue(
              Building(type: BuildingType.lumberCamp),
            ),
      );
      expect(settlement.assetValue, 140);
    });

    test('empty settlement starts at development level 1', () {
      final settlement = Settlement(
        id: 'empty',
        name: 'Empty',
        regionId: RegionId.oldwood,
      );
      expect(settlement.hasBuildings, isFalse);
      expect(settlement.buildingCount, 0);
      expect(settlement.buildingLevels, 0);
      expect(settlement.developmentLevel, 1);
      expect(settlement.assetValue, 0);
    });

    test('rejects blank id or name, duplicates, and out-of-range levels', () {
      expect(
        () => Settlement(id: '  ', name: 'Seat', regionId: RegionId.oldwood),
        throwsArgumentError,
      );
      expect(
        () => Settlement(id: 'id', name: ' ', regionId: RegionId.oldwood),
        throwsArgumentError,
      );
      expect(
        () => Settlement(
          id: 'id',
          name: 'Seat',
          regionId: RegionId.oldwood,
          buildings: [
            Building(type: BuildingType.farm),
            Building(type: BuildingType.farm, level: 2),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => Settlement(
          id: 'id',
          name: 'Seat',
          regionId: RegionId.oldwood,
          buildings: [Building(type: BuildingType.farm, level: 4)],
        ),
        throwsArgumentError,
      );
    });

    test('canonicalizes building order and supports immutable updates', () {
      final a = Settlement(
        id: 'same',
        name: 'Seat',
        regionId: RegionId.oldwood,
        buildings: [
          Building(type: BuildingType.market),
          Building(type: BuildingType.farm),
        ],
      );
      final b = Settlement(
        id: 'same',
        name: 'Seat',
        regionId: RegionId.oldwood,
        buildings: [
          Building(type: BuildingType.farm),
          Building(type: BuildingType.market),
        ],
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.buildings.first.type, BuildingType.farm);

      final updated = a.withBuildings([
        ...a.buildings,
        Building(type: BuildingType.fortress),
      ]);
      expect(updated.buildingCount, 3);
      expect(a.buildingCount, 2);
      expect(updated.copyWith(name: 'New Seat').name, 'New Seat');
      expect(updated.copyWith().id, a.id);
      expect(a, isNot(updated));
    });
  });

  group('Territory', () {
    Settlement settlement(String id, RegionId regionId) =>
        Settlement(id: id, name: id, regionId: regionId);

    test('represents owned, unclaimed, and populated regions', () {
      final unclaimed = Territory(regionId: RegionId.oldwood);
      expect(unclaimed.isOwned, isFalse);
      expect(unclaimed.ownerId, isNull);
      expect(unclaimed.settlementCount, 0);
      expect(unclaimed.buildingCount, 0);

      final owned = Territory(
        regionId: RegionId.ironMountains,
        ownerId: 'p0',
        settlements: [
          settlement('b', RegionId.ironMountains),
          settlement('a', RegionId.ironMountains),
        ],
      );
      expect(owned.isOwned, isTrue);
      expect(owned.ownerId, 'p0');
      expect(owned.settlementCount, 2);
      expect(owned.settlements.map((item) => item.id), ['a', 'b']);
      expect(owned.settlementById('a')?.id, 'a');
      expect(owned.settlementById('missing'), isNull);
    });

    test('rejects invalid owner and settlement placement', () {
      expect(
        () => Territory(regionId: RegionId.oldwood, ownerId: '  '),
        throwsArgumentError,
      );
      expect(
        () => Territory(
          regionId: RegionId.oldwood,
          settlements: [settlement('a', RegionId.oldwood)],
        ),
        throwsArgumentError,
      );
      expect(
        () => Territory(
          regionId: RegionId.oldwood,
          ownerId: 'p0',
          settlements: [settlement('a', RegionId.ironMountains)],
        ),
        throwsArgumentError,
      );
      expect(
        () => Territory(
          regionId: RegionId.oldwood,
          ownerId: 'p0',
          settlements: [
            settlement('a', RegionId.oldwood),
            settlement('a', RegionId.oldwood),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('returns immutable updated copies', () {
      final base = Territory(regionId: RegionId.oldwood, ownerId: 'p0');
      final occupied = base.withSettlement(settlement('s1', RegionId.oldwood));
      expect(occupied.ownerId, 'p0');
      expect(occupied.settlementCount, 1);
      expect(base.settlementCount, 0);

      final replaced = occupied.withSettlement(
        Settlement(
          id: 's1',
          name: 'Renamed',
          regionId: RegionId.oldwood,
          buildings: [Building(type: BuildingType.farm)],
        ),
      );
      expect(replaced.settlementCount, 1);
      expect(replaced.settlementById('s1')?.name, 'Renamed');
      expect(replaced.settlementById('s1')?.buildingCount, 1);

      final reassigned = occupied.withOwner('p1');
      expect(reassigned.ownerId, 'p1');
      expect(reassigned.settlements, occupied.settlements);
      expect(() => occupied.withOwner(null), throwsArgumentError);

      final empty = base.withOwner(null);
      expect(empty.ownerId, isNull);
      expect(base, isNot(occupied));
      expect(base, Territory(regionId: RegionId.oldwood, ownerId: 'p0'));
      expect(
        base.hashCode,
        Territory(regionId: RegionId.oldwood, ownerId: 'p0').hashCode,
      );
      expect(base, isNot(Territory(regionId: RegionId.oldwood)));
    });
  });

  group('StartingDomain', () {
    test('every starting settlement is one identical level-1 Farm', () {
      expect(StartingDomain.startingBuilding.type, BuildingType.farm);
      expect(StartingDomain.startingBuilding.level, 1);
      expect(StartingDomain.economicValue, 40);

      final first = StartingDomain.createSettlement(
        playerId: 'p0',
        regionId: RegionId.verdantPlains,
      );
      final second = StartingDomain.createSettlement(
        playerId: 'p1',
        regionId: RegionId.ironMountains,
      );
      expect(first.id, 'p0-seat');
      expect(second.id, 'p1-seat');
      expect(first.name, 'Verdant Plains Seat');
      expect(second.name, 'Iron Mountains Seat');
      expect(first.regionId, RegionId.verdantPlains);
      expect(first.buildings, [StartingDomain.startingBuilding]);
      expect(first.developmentLevel, 2);
      expect(first.assetValue, 40);
      expect(
        first.buildings,
        second.buildings,
        reason: 'Starting buildings must not vary by region or player',
      );
      expect(first.copyWith().assetValue, second.assetValue);
    });
  });
}
