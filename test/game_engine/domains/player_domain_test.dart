import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void main() {
  group('PlayerDomain', () {
    test(
      'exposes treasury, holdings, economy, and statistics for a player',
      () {
        final state = initialize(seed: 2026, players: playersForCount(3));
        final domain = state.domainOf('p1');

        expect(domain.playerId, 'p1');
        expect(domain.resources, StartingEconomy.standard);
        expect(domain.treasury, 100);
        expect(domain.regions, hasLength(1));
        expect(domain.regions.single, state.regionsOwnedBy('p1').single);
        expect(domain.settlements, hasLength(1));
        expect(domain.settlements.single.id, 'p1-seat');
        expect(domain.settlements.single.regionId, domain.regions.single.id);
        expect(domain.buildings, [StartingDomain.startingBuilding]);
        expect(domain.ownsRegion(domain.regions.single.id), isTrue);
        expect(
          domain.ownsRegion(state.regionsOwnedBy('p0').single.id),
          isFalse,
        );

        expect(
          domain.economy,
          DomainEconomy(
            production: inventory(grain: 6),
            maintenance: inventory(crown: 2),
            marketIncome: 0,
          ),
        );
        expect(
          domain.statistics,
          const DomainStatistics(
            regionCount: 1,
            settlementCount: 1,
            buildingCount: 1,
            buildingLevels: 1,
            developmentLevel: 2,
            defence: 0,
            researchCapacity: 0,
            assetValue: 40,
            totalEconomicValue: 600,
          ),
        );
        expect(domain.totalEconomicValue, 600);

        final snapshot = state.domainOf('p1');
        expect(snapshot, domain);
        expect(snapshot.hashCode, domain.hashCode);
        expect(state.domains, hasLength(3));
        expect(state.domains.map((item) => item.playerId), ['p0', 'p1', 'p2']);
        for (final item in state.domains) {
          expect(item, state.domainOf(item.playerId));
        }
        expect(() => state.domainOf('ghost'), throwsArgumentError);
      },
    );

    test(
      'aggregates buildings, development, defence, research, and economy',
      () {
        final state = customState(
          players: [playerState('p0', FactionId.houseSolmaren)],
          owners: {RegionId.easternCoast: 'p0'},
          settlements: {
            RegionId.easternCoast: [
              Settlement(
                id: 'capital',
                name: 'Capital',
                regionId: RegionId.easternCoast,
                buildings: [
                  Building(type: BuildingType.farm),
                  Building(type: BuildingType.fortress, level: 2),
                  Building(type: BuildingType.university, level: 2),
                  Building(type: BuildingType.market),
                  Building(type: BuildingType.port),
                ],
              ),
            ],
          },
        );

        final domain = state.domainOf('p0');
        expect(domain.settlements.single.developmentLevel, 8);
        expect(domain.buildings, hasLength(5));
        expect(
          domain.economy,
          DomainEconomy(
            production: inventory(grain: 6),
            maintenance: inventory(crown: 19),
            marketIncome: 18,
          ),
        );
        expect(
          domain.statistics,
          const DomainStatistics(
            regionCount: 1,
            settlementCount: 1,
            buildingCount: 5,
            buildingLevels: 7,
            developmentLevel: 8,
            defence: 14,
            researchCapacity: 6,
            assetValue: 825,
            totalEconomicValue: 1385,
          ),
        );
        expect(domain.treasury, 100);
        expect(domain.statistics.totalEconomicValue, 560 + 825);
      },
    );

    test('domains are independent snapshots per player', () {
      final state = initialize(players: playersForCount(4));
      final p0 = state.domainOf('p0');
      final p1 = state.domainOf('p1');

      expect(p0.playerId, isNot(p1.playerId));
      expect(p0.regions.single.id, isNot(p1.regions.single.id));
      expect(p0.settlements.single.id, isNot(p1.settlements.single.id));
      expect(p0.statistics, p1.statistics);
      expect(p0.economy, p1.economy);
      expect(p0, isNot(p1));
      expect(p0.treasury, p1.treasury);
    });
  });

  group('Starting domain fairness', () {
    DomainEconomy startingEconomy() => DomainEconomy(
      production: inventory(grain: 6),
      maintenance: inventory(crown: 2),
      marketIncome: 0,
    );

    const startingStatistics = DomainStatistics(
      regionCount: 1,
      settlementCount: 1,
      buildingCount: 1,
      buildingLevels: 1,
      developmentLevel: 2,
      defence: 0,
      researchCapacity: 0,
      assetValue: 40,
      totalEconomicValue: 600,
    );

    void expectEquivalentStartingDomain(PlayerDomain domain) {
      expect(domain.resources, StartingEconomy.standard);
      expect(domain.resources.totalEconomicValue, 560);
      expect(domain.treasury, 100);
      expect(domain.economy, startingEconomy());
      expect(domain.statistics, startingStatistics);
      expect(domain.regions, hasLength(1));
      expect(domain.settlements, hasLength(1));
      expect(domain.buildings, [StartingDomain.startingBuilding]);

      final settlement = domain.settlements.single;
      expect(settlement.id, '${domain.playerId}-seat');
      expect(settlement.regionId, domain.regions.single.id);
      expect(settlement.name, '${domain.regions.single.name} Seat');
      expect(settlement.buildings, [StartingDomain.startingBuilding]);
      expect(settlement.developmentLevel, 2);
      expect(settlement.assetValue, 40);
    }

    test('all eight factions start with equivalent domains and values', () {
      final players = [
        for (final faction in FactionId.values)
          profile('p-${faction.name}', faction),
      ];
      final state = initialize(seed: 2026, players: players);

      expect(state.playerCount, 8);
      expect(state.unclaimedRegions, isEmpty);
      expect(state.settlements, hasLength(8));
      expect(
        state.settlements.map((settlement) => settlement.id).toSet(),
        hasLength(8),
      );

      for (final domain in state.domains) {
        expectEquivalentStartingDomain(domain);
      }
      expect(state.domains.map((domain) => domain.resources).toSet(), {
        StartingEconomy.standard,
      });
      expect(state.domains.map((domain) => domain.economy).toSet(), {
        startingEconomy(),
      });
      expect(state.domains.map((domain) => domain.statistics).toSet(), {
        startingStatistics,
      });
      expect(
        state.domains
            .map((domain) => domain.settlements.single.buildings)
            .map((buildings) => buildings.single)
            .toSet(),
        {StartingDomain.startingBuilding},
      );
    });

    test('starting domain value is equal across difficulty and seed', () {
      for (final difficulty in GameDifficulty.values) {
        for (final seed in [0, 1, 42, -7, 99991]) {
          final players = [
            for (final faction in FactionId.values)
              profile('p-${faction.name}', faction),
          ];
          final state = initialize(
            seed: seed,
            difficulty: difficulty,
            players: players,
          );
          for (final domain in state.domains) {
            expectEquivalentStartingDomain(domain);
          }
        }
      }
    });

    test('every player count 2-8 starts with equivalent domains', () {
      for (var count = 2; count <= 8; count++) {
        for (final seed in [0, 7, 2026]) {
          final state = initialize(seed: seed, players: playersForCount(count));
          expect(state.settlements, hasLength(count));
          expect(state.unclaimedRegions, hasLength(8 - count));
          for (final domain in state.domains) {
            expectEquivalentStartingDomain(domain);
          }
          for (final region in state.unclaimedRegions) {
            expect(state.territoryOf(region.id).settlements, isEmpty);
            expect(state.territoryOf(region.id).isOwned, isFalse);
          }
        }
      }
    });

    test('regional differences are opportunities, not starting wealth', () {
      final players = [
        for (final faction in FactionId.values)
          profile('p-${faction.name}', faction),
      ];
      final state = initialize(seed: 2026, players: players);

      // Every region has distinct terrain and varied base yields, yet all
      // starting inventories, buildings, economies, and values are identical.
      expect(
        state.world.regions.map((region) => region.terrain).toSet(),
        hasLength(8),
      );
      expect(
        state.world.regions
            .map((region) => region.resourceYield.totalEconomicValue)
            .toSet()
            .length,
        greaterThan(1),
      );
      for (final domain in state.domains) {
        expect(domain.resources, StartingEconomy.standard);
        expect(domain.statistics, startingStatistics);
        expect(domain.economy, startingEconomy());
        // Regional base yields are not added to starting inventory or
        // automatic building production.
        for (final type in ResourceType.values) {
          expect(domain.resources[type], StartingEconomy.standard[type]);
        }
      }
    });
  });
}
