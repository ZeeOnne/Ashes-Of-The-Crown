import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void main() {
  group('EconomyCalculator', () {
    test('sums production, maintenance, income, defence, and research', () {
      final settlement = Settlement(
        id: 's',
        name: 'Seat',
        regionId: RegionId.verdantPlains,
        buildings: [
          Building(type: BuildingType.farm),
          Building(type: BuildingType.fortress),
          Building(type: BuildingType.university),
          Building(type: BuildingType.market),
          Building(type: BuildingType.port),
        ],
      );

      final economy = EconomyCalculator.summarize([settlement]);
      expect(economy.production, inventory(grain: 6));
      // Farm 2 + Fortress 4 + University 4 + Market 2 + Port 3 = 15.
      expect(economy.maintenance, inventory(crown: 15));
      expect(economy.marketIncome, 18);
      expect(economy.isEmpty, isFalse);
      expect(EconomyCalculator.productionOf([settlement]), inventory(grain: 6));
      expect(
        EconomyCalculator.maintenanceOf([settlement]),
        inventory(crown: 15),
      );
      expect(EconomyCalculator.marketIncomeOf([settlement]), 18);
      expect(EconomyCalculator.defenceOf([settlement]), 8);
      expect(EconomyCalculator.researchCapacityOf([settlement]), 3);
      expect(EconomyCalculator.buildingCountOf([settlement]), 5);
      expect(EconomyCalculator.buildingLevelsOf([settlement]), 5);
      expect(EconomyCalculator.assetValueOf([settlement]), greaterThan(0));
    });

    test('empty settlement collection has an empty economy', () {
      final economy = EconomyCalculator.summarize(const []);
      expect(economy.production, ResourceInventory.zero());
      expect(economy.maintenance, ResourceInventory.zero());
      expect(economy.marketIncome, 0);
      expect(economy.isEmpty, isTrue);
      expect(EconomyCalculator.defenceOf(const []), 0);
      expect(EconomyCalculator.researchCapacityOf(const []), 0);
      expect(EconomyCalculator.assetValueOf(const []), 0);
    });

    test('sums across every owned settlement and building level', () {
      final settlements = [
        Settlement(
          id: 'a',
          name: 'A',
          regionId: RegionId.verdantPlains,
          buildings: [
            Building(type: BuildingType.farm, level: 2),
            Building(type: BuildingType.market, level: 2),
          ],
        ),
        Settlement(
          id: 'b',
          name: 'B',
          regionId: RegionId.ironMountains,
          buildings: [
            Building(type: BuildingType.ironMine, level: 3),
            Building(type: BuildingType.port, level: 3),
          ],
        ),
      ];
      final economy = EconomyCalculator.summarize(settlements);
      expect(economy.production, inventory(grain: 10, iron: 10));
      // Farm 3 + Market 4 + Iron Mine 6 + Port 7 = 20.
      expect(economy.maintenance, inventory(crown: 20));
      expect(economy.marketIncome, 14 + 24);
    });
  });

  group('EconomicCycle', () {
    test('adds production and deducts maintenance for every player', () {
      final original = initialize();
      final result = EconomicCycle.run(original);

      expect(result.reports, hasLength(2));
      expect(result.reports.map((report) => report.playerId), ['p0', 'p1']);
      expect(result.reportFor('p0').production, inventory(grain: 6));
      expect(result.reportFor('p0').maintenance, inventory(crown: 2));
      expect(result.reportFor('p0').marketIncome, 0);
      expect(result.reportFor('p0').resourcesBefore, StartingEconomy.standard);
      expect(
        result.reportFor('p0').resourcesAfter,
        StartingEconomy.standard - inventory(crown: 2) + inventory(grain: 6),
      );
      expect(() => result.reportFor('missing'), throwsArgumentError);

      for (final player in result.state.players) {
        expect(player.resources.crown, 98);
        expect(player.resources.grain, 56);
        expect(player.resources.timber, 40);
        expect(player.resources.iron, 30);
        expect(player.resources.stone, 30);
        expect(player.resources.luxuryGoods, 10);
        expect(player.resources.influence, 20);
      }

      // Original state is immutable and unchanged.
      for (final player in original.players) {
        expect(player.resources, StartingEconomy.standard);
      }
      expect(result.state, isNot(original));
      expect(result.state.settlements, original.settlements);
      expect(result.state.regionOwners, original.regionOwners);
    });

    test('is deterministic and repeatable from the same state', () {
      final state = initialize(seed: 2026);
      final first = EconomicCycle.run(state);
      final second = EconomicCycle.run(state);

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first.state, second.state);
      expect(EconomicCycle.advance(state), first.state);

      final third = EconomicCycle.run(first.state);
      expect(third.reportFor('p0').resourcesBefore.crown, 98);
      expect(third.reportFor('p0').resourcesAfter.crown, 96);
      expect(third.reportFor('p0').resourcesAfter.grain, 62);
    });

    test('applies Market income after production and maintenance', () {
      final start = initialize();
      final withMarket = ConstructionRules.constructBuilding(
        start,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      expect(withMarket.domainOf('p0').economy.marketIncome, 8);

      final result = EconomicCycle.run(withMarket);
      final p0Before = withMarket.playerById('p0')!.resources;
      expect(p0Before.crown, 70);
      expect(p0Before.grain, 50);
      expect(p0Before.timber, 20);
      expect(p0Before.stone, 20);

      // Grain 50 + 6 production; Crown 70 - 4 maintenance + 8 income.
      expect(
        result.state.playerById('p0')!.resources,
        inventory(
          crown: 74,
          grain: 56,
          timber: 20,
          iron: 30,
          stone: 20,
          luxuryGoods: 10,
          influence: 20,
        ),
      );
      final p0Report = result.reportFor('p0');
      expect(p0Report.production, inventory(grain: 6));
      expect(p0Report.maintenance, inventory(crown: 4));
      expect(p0Report.marketIncome, 8);
      expect(p0Report.resourcesAfter, result.state.playerById('p0')!.resources);

      // The other player still resolves an ordinary cycle.
      expect(result.reportFor('p1').marketIncome, 0);
      expect(result.state.playerById('p1')!.resources.crown, 98);
      expect(result.state.playerById('p1')!.resources.grain, 56);
    });

    test(
      'resolves production and market income across multiple settlements',
      () {
        final state = customState(
          players: [playerState('p0', FactionId.houseValtherion)],
          owners: {RegionId.easternCoast: 'p0'},
          settlements: {
            RegionId.easternCoast: [
              Settlement(
                id: 'market-town',
                name: 'Market Town',
                regionId: RegionId.easternCoast,
                buildings: [
                  Building(type: BuildingType.farm),
                  Building(type: BuildingType.market),
                ],
              ),
              Settlement(
                id: 'harbor',
                name: 'Harbor',
                regionId: RegionId.easternCoast,
                buildings: [
                  Building(type: BuildingType.lumberCamp),
                  Building(type: BuildingType.port),
                ],
              ),
            ],
          },
        );
        final economy = state.domainOf('p0').economy;
        expect(economy.production, inventory(grain: 6, timber: 5));
        expect(economy.maintenance, inventory(crown: 9));
        expect(economy.marketIncome, 18);

        final result = EconomicCycle.run(state);
        expect(
          result.state.playerById('p0')!.resources,
          inventory(
            crown: 109,
            grain: 56,
            timber: 45,
            iron: 30,
            stone: 30,
            luxuryGoods: 10,
            influence: 20,
          ),
        );
        expect(
          result.reportFor('p0').production,
          inventory(grain: 6, timber: 5),
        );
        expect(result.reportFor('p0').maintenance, inventory(crown: 9));
        expect(result.reportFor('p0').marketIncome, 18);
      },
    );

    test('leaves a domain without settlements unchanged', () {
      final state = customState(
        players: [playerState('p0', FactionId.houseNocteris)],
        owners: const {},
      );
      final result = EconomicCycle.run(state);
      expect(
        result.state.playerById('p0')!.resources,
        StartingEconomy.standard,
      );
      expect(result.reportFor('p0').production, ResourceInventory.zero());
      expect(result.reportFor('p0').maintenance, ResourceInventory.zero());
      expect(result.reportFor('p0').marketIncome, 0);
      expect(result.state, state);
    });

    test('throws with shortfall when maintenance cannot be paid', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseThornwyck,
            resources: inventory(crown: 1),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 's',
              name: 'Seat',
              regionId: RegionId.verdantPlains,
              buildings: [Building(type: BuildingType.farm)],
            ),
          ],
        },
      );

      try {
        EconomicCycle.run(state);
        fail('Expected EconomicCycleException');
      } on EconomicCycleException catch (error) {
        expect(error.playerId, 'p0');
        expect(error.shortfall, inventory(crown: 1));
        expect(error.toString(), contains('p0'));
        expect(error.toString(), contains('shortfall'));
      }

      // Failure leaves the original state and inventories untouched.
      expect(state.playerById('p0')!.resources, inventory(crown: 1));
    });

    test('market income cannot rescue unpaid maintenance because of order', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: ResourceInventory.zero(),
          ),
        ],
        owners: {RegionId.easternCoast: 'p0'},
        settlements: {
          RegionId.easternCoast: [
            Settlement(
              id: 's',
              name: 'Market Seat',
              regionId: RegionId.easternCoast,
              buildings: [Building(type: BuildingType.market)],
            ),
          ],
        },
      );
      expect(state.domainOf('p0').economy.marketIncome, 8);

      try {
        EconomicCycle.run(state);
        fail('Expected EconomicCycleException');
      } on EconomicCycleException catch (error) {
        expect(error.shortfall, inventory(crown: 2));
      }
      expect(state.playerById('p0')!.resources, ResourceInventory.zero());
    });

    test('never produces negative resource amounts in the resulting state', () {
      final state = initialize();
      final result = EconomicCycle.run(state);
      for (final player in result.state.players) {
        for (final type in ResourceType.values) {
          expect(player.resources[type], greaterThanOrEqualTo(0));
        }
      }
      final report = result.reportFor('p0');
      expect(
        report.resourcesAfter.totalEconomicValue,
        greaterThan(report.resourcesBefore.totalEconomicValue),
      );
    });
  });
}
