import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

Matcher throwsConstructionError(ConstructionError error) {
  return throwsA(
    isA<ConstructionException>().having((e) => e.error, 'error', error),
  );
}

void main() {
  group('ConstructionRules.constructBuilding', () {
    test('deducts catalog cost, adds level 1, and preserves other state', () {
      final original = initialize();
      final updated = ConstructionRules.constructBuilding(
        original,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );

      final p0 = updated.playerById('p0')!;
      final cost = BuildingCatalog.byType(BuildingType.lumberCamp)
          .constructionCost;
      expect(cost, inventory(crown: 20, stone: 5));
      expect(p0.resources, StartingEconomy.standard - cost);
      expect(p0.resources.crown, 80);
      expect(p0.resources.stone, 25);
      expect(p0.resources.grain, 50);
      expect(p0.treasury, 80);

      final p1 = updated.playerById('p1')!;
      expect(p1.resources, StartingEconomy.standard);
      expect(updated.settlementById('p1-seat')!.buildingCount, 1);

      final settlement = updated.settlementById('p0-seat')!;
      expect(settlement.regionId, original.regionsOwnedBy('p0').single.id);
      expect(settlement.hasBuilding(BuildingType.farm), isTrue);
      expect(settlement.levelOf(BuildingType.lumberCamp), 1);
      expect(settlement.buildings.last.type, BuildingType.lumberCamp);
      expect(settlement.developmentLevel, 3);
      expect(updated.ownerIdOf(settlement.regionId), 'p0');
      expect(updated.regionOwners, original.regionOwners);

      final domain = updated.domainOf('p0');
      expect(domain.economy.production, inventory(grain: 6, timber: 5));
      expect(domain.economy.maintenance, inventory(crown: 4));
      expect(domain.economy.marketIncome, 0);
      expect(domain.statistics.regionCount, 1);
      expect(domain.statistics.settlementCount, 1);
      expect(domain.statistics.buildingCount, 2);
      expect(domain.statistics.buildingLevels, 2);
      expect(domain.statistics.developmentLevel, 3);
      expect(domain.statistics.assetValue, 70);
      expect(domain.statistics.totalEconomicValue, 600);
      expect(
        original.domainOf('p0').statistics.totalEconomicValue,
        domain.statistics.totalEconomicValue,
        reason: 'Construction converts resources into equal asset value',
      );

      // Immutable updates leave the original state untouched.
      expect(original.playerById('p0')!.resources, StartingEconomy.standard);
      expect(original.settlementById('p0-seat')!.buildingCount, 1);
      expect(original.settlementById('p0-seat')!.developmentLevel, 2);
      expect(updated, isNot(original));

      final repeated = ConstructionRules.constructBuilding(
        original,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );
      expect(repeated, updated);
      expect(repeated.hashCode, updated.hashCode);
    });

    test(
      'constructs a Market that supplies income and is affordable initially',
      () {
        final original = initialize();
        final updated = ConstructionRules.constructBuilding(
          original,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.market,
        );

        final p0 = updated.playerById('p0')!;
        expect(
          p0.resources,
          StartingEconomy.standard -
              inventory(crown: 30, timber: 20, stone: 10),
        );
        expect(p0.treasury, 70);
        final settlement = updated.settlementById('p0-seat')!;
        expect(settlement.levelOf(BuildingType.market), 1);
        expect(settlement.developmentLevel, 3);

        final economy = updated.domainOf('p0').economy;
        expect(economy.production, inventory(grain: 6));
        expect(economy.maintenance, inventory(crown: 4));
        expect(economy.marketIncome, 8);
        expect(updated.domainOf('p0').statistics.totalEconomicValue, 600);
      },
    );

    test(
      'rejects unknown player, unknown settlement, and non-owned settlement',
      () {
        final state = initialize();

        expect(
          () => ConstructionRules.constructBuilding(
            state,
            playerId: 'ghost',
            settlementId: 'p0-seat',
            type: BuildingType.lumberCamp,
          ),
          throwsConstructionError(ConstructionError.unknownPlayer),
        );
        expect(
          () => ConstructionRules.constructBuilding(
            state,
            playerId: 'p0',
            settlementId: 'missing',
            type: BuildingType.lumberCamp,
          ),
          throwsConstructionError(ConstructionError.unknownSettlement),
        );
        expect(
          () => ConstructionRules.constructBuilding(
            state,
            playerId: 'p1',
            settlementId: 'p0-seat',
            type: BuildingType.lumberCamp,
          ),
          throwsConstructionError(ConstructionError.settlementNotOwned),
        );
        expect(
          () => ConstructionRules.constructBuilding(
            state,
            playerId: 'p0',
            settlementId: 'p1-seat',
            type: BuildingType.lumberCamp,
          ),
          throwsConstructionError(ConstructionError.settlementNotOwned),
        );
      },
    );

    test('rejects constructing a building that already exists', () {
      final state = initialize();
      expect(
        () => ConstructionRules.constructBuilding(
          state,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.farm,
        ),
        throwsConstructionError(ConstructionError.buildingAlreadyExists),
      );
    });

    test('rejects construction when development requirements are unmet', () {
      final state = initialize();
      expect(
        () => ConstructionRules.constructBuilding(
          state,
          playerId: 'p0',
          settlementId: 'p0-seat',
          type: BuildingType.university,
        ),
        throwsConstructionError(ConstructionError.requirementsNotMet),
      );

      final nonCoastal = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseVeyr,
            resources: inventory(
              crown: 500,
              grain: 100,
              timber: 500,
              iron: 100,
              stone: 500,
              luxuryGoods: 100,
              influence: 100,
            ),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 's',
              name: 'Inland Seat',
              regionId: RegionId.verdantPlains,
              buildings: [
                Building(type: BuildingType.farm, level: 2),
                Building(type: BuildingType.lumberCamp),
                Building(type: BuildingType.quarry),
              ],
            ),
          ],
        },
      );
      expect(nonCoastal.settlementById('s')!.developmentLevel, 5);
      expect(
        () => ConstructionRules.constructBuilding(
          nonCoastal,
          playerId: 'p0',
          settlementId: 's',
          type: BuildingType.port,
        ),
        throwsA(
          isA<ConstructionException>()
              .having(
                (e) => e.error,
                'error',
                ConstructionError.requirementsNotMet,
              )
              .having((e) => e.message, 'message', contains('Coast')),
        ),
      );
    });

    test('reasons about insufficient resources with an exact shortfall', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 10, grain: 5),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 's',
              name: 'Poor Seat',
              regionId: RegionId.verdantPlains,
            ),
          ],
        },
      );

      try {
        ConstructionRules.constructBuilding(
          state,
          playerId: 'p0',
          settlementId: 's',
          type: BuildingType.farm,
        );
        fail('Expected ConstructionException');
      } on ConstructionException catch (error) {
        expect(error.error, ConstructionError.insufficientResources);
        expect(error.shortfall, inventory(crown: 10, timber: 10));
        expect(error.toString(), contains('insufficientResources'));
      }
      expect(state.settlementById('s')!.buildingCount, 0);
    });
  });

  group('ConstructionRules.upgradeBuilding', () {
    test('deducts upgrade cost and improves level, production, and upkeep', () {
      final start = initialize();
      final withLumber = ConstructionRules.constructBuilding(
        start,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.lumberCamp,
      );
      expect(withLumber.settlementById('p0-seat')!.developmentLevel, 3);

      final upgraded = ConstructionRules.upgradeBuilding(
        withLumber,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.farm,
      );
      final p0 = upgraded.playerById('p0')!;
      final upgradeCost = BuildingCatalog.byType(BuildingType.farm)
          .levelDefinition(2)
          .cost;
      expect(upgradeCost, inventory(crown: 30, timber: 15, stone: 5));
      expect(
        p0.resources,
        withLumber.playerById('p0')!.resources - upgradeCost,
      );
      expect(p0.resources.crown, 50);
      expect(p0.resources.timber, 25);
      expect(p0.resources.stone, 20);

      final settlement = upgraded.settlementById('p0-seat')!;
      expect(settlement.levelOf(BuildingType.farm), 2);
      expect(settlement.levelOf(BuildingType.lumberCamp), 1);
      expect(settlement.buildingLevels, 3);
      expect(settlement.developmentLevel, 4);
      expect(settlement.assetValue, 140);

      final domain = upgraded.domainOf('p0');
      expect(domain.economy.production, inventory(grain: 10, timber: 5));
      expect(domain.economy.maintenance, inventory(crown: 5));
      expect(domain.statistics.buildingLevels, 3);
      expect(domain.statistics.developmentLevel, 4);
      expect(domain.statistics.totalEconomicValue, 600);

      expect(
        withLumber.settlementById('p0-seat')!.levelOf(BuildingType.farm),
        1,
      );
      expect(withLumber.playerById('p0')!.resources.crown, 80);
    });

    test(
      'supports reaching maximum level and then rejects further upgrades',
      () {
        final state = customState(
          players: [
            playerState(
              'p0',
              FactionId.houseBlackmere,
              resources: inventory(
                crown: 1000,
                grain: 100,
                timber: 500,
                iron: 100,
                stone: 500,
                luxuryGoods: 100,
                influence: 100,
              ),
            ),
          ],
          owners: {RegionId.ironMountains: 'p0'},
          settlements: {
            RegionId.ironMountains: [
              Settlement(
                id: 's',
                name: 'High Seat',
                regionId: RegionId.ironMountains,
                buildings: [
                  Building(type: BuildingType.farm),
                  Building(type: BuildingType.lumberCamp),
                  Building(type: BuildingType.quarry),
                  Building(type: BuildingType.ironMine),
                  Building(type: BuildingType.fortress),
                ],
              ),
            ],
          },
        );
        expect(state.settlementById('s')!.developmentLevel, 6);
        final before = state.playerById('p0')!.resources;

        final level2 = ConstructionRules.upgradeBuilding(
          state,
          playerId: 'p0',
          settlementId: 's',
          type: BuildingType.farm,
        );
        expect(level2.settlementById('s')!.levelOf(BuildingType.farm), 2);
        final level3 = ConstructionRules.upgradeBuilding(
          level2,
          playerId: 'p0',
          settlementId: 's',
          type: BuildingType.farm,
        );
        expect(level3.settlementById('s')!.levelOf(BuildingType.farm), 3);
        expect(level3.settlementById('s')!.developmentLevel, 8);

        final farm = BuildingCatalog.byType(BuildingType.farm);
        final expectedSpent =
            farm.levelDefinition(2).cost + farm.levelDefinition(3).cost;
        expect(level3.playerById('p0')!.resources, before - expectedSpent);
        expect(
          level3.domainOf('p0').statistics.totalEconomicValue,
          state.domainOf('p0').statistics.totalEconomicValue,
        );

        expect(
          () => ConstructionRules.upgradeBuilding(
            level3,
            playerId: 'p0',
            settlementId: 's',
            type: BuildingType.farm,
          ),
          throwsConstructionError(ConstructionError.maximumLevelReached),
        );
      },
    );

    test(
      'rejects upgrading an absent building and unmet upgrade requirements',
      () {
        final state = initialize();
        expect(
          () => ConstructionRules.upgradeBuilding(
            state,
            playerId: 'p0',
            settlementId: 'p0-seat',
            type: BuildingType.market,
          ),
          throwsConstructionError(ConstructionError.buildingNotFound),
        );
        // Only the capital Farm exists, so development level 2 is below the
        // level-2 Farm requirement of 3.
        expect(
          () => ConstructionRules.upgradeBuilding(
            state,
            playerId: 'p0',
            settlementId: 'p0-seat',
            type: BuildingType.farm,
          ),
          throwsConstructionError(ConstructionError.requirementsNotMet),
        );
      },
    );

    test('requires a Market before upgrading a Port to level 2', () {
      final coastalState = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseVeyr,
            resources: inventory(
              crown: 500,
              grain: 100,
              timber: 500,
              iron: 100,
              stone: 500,
              luxuryGoods: 100,
              influence: 100,
            ),
          ),
        ],
        owners: {RegionId.easternCoast: 'p0'},
        settlements: {
          RegionId.easternCoast: [
            Settlement(
              id: 'port-seat',
              name: 'Port Seat',
              regionId: RegionId.easternCoast,
              buildings: [
                Building(type: BuildingType.port),
                Building(type: BuildingType.farm, level: 2),
                Building(type: BuildingType.lumberCamp),
                Building(type: BuildingType.quarry),
              ],
            ),
          ],
        },
      );
      expect(coastalState.settlementById('port-seat')!.developmentLevel, 6);

      expect(
        () => ConstructionRules.upgradeBuilding(
          coastalState,
          playerId: 'p0',
          settlementId: 'port-seat',
          type: BuildingType.port,
        ),
        throwsA(
          isA<ConstructionException>()
              .having(
                (e) => e.error,
                'error',
                ConstructionError.requirementsNotMet,
              )
              .having((e) => e.message, 'message', contains('Market')),
        ),
      );

      final withMarket = customState(
        players: coastalState.players,
        owners: {RegionId.easternCoast: 'p0'},
        settlements: {
          RegionId.easternCoast: [
            coastalState
                .settlementById('port-seat')!
                .copyWith(
                  buildings: [
                    ...coastalState.settlementById('port-seat')!.buildings,
                    Building(type: BuildingType.market),
                  ],
                ),
          ],
        },
      );
      final upgraded = ConstructionRules.upgradeBuilding(
        withMarket,
        playerId: 'p0',
        settlementId: 'port-seat',
        type: BuildingType.port,
      );
      expect(
        upgraded.settlementById('port-seat')!.levelOf(BuildingType.port),
        2,
      );
      expect(
        upgraded.playerById('p0')!.resources,
        withMarket.playerById('p0')!.resources -
            BuildingCatalog.byType(BuildingType.port).levelDefinition(2).cost,
      );
    });

    test('rejects an unaffordable upgrade without mutating state', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseThornwyck,
            resources: ResourceInventory.zero(),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 's',
              name: 'Empty Coffers',
              regionId: RegionId.verdantPlains,
              buildings: [
                Building(type: BuildingType.farm),
                Building(type: BuildingType.lumberCamp),
              ],
            ),
          ],
        },
      );
      expect(state.settlementById('s')!.developmentLevel, 3);

      try {
        ConstructionRules.upgradeBuilding(
          state,
          playerId: 'p0',
          settlementId: 's',
          type: BuildingType.farm,
        );
        fail('Expected ConstructionException');
      } on ConstructionException catch (error) {
        expect(error.error, ConstructionError.insufficientResources);
        expect(error.shortfall, inventory(crown: 30, timber: 15, stone: 5));
      }
      expect(state.settlementById('s')!.levelOf(BuildingType.farm), 1);
      expect(state.playerById('p0')!.resources, ResourceInventory.zero());
    });
  });
}
