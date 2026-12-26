import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void _expectReportBalanced(EconomicCycleReport report, GameState state) {
  final recomputed = report.resourcesBefore
      .add(report.production)
      .add(inventory(crown: report.liquidationProceeds))
      .subtract(report.maintenance)
      .add(inventory(crown: report.marketIncome));

  expect(recomputed, report.resourcesAfter, reason: report.playerId);
  expect(report.resourcesAfter, state.playerById(report.playerId)!.resources);
  for (final type in ResourceType.values) {
    expect(report.resourcesAfter[type], greaterThanOrEqualTo(0));
  }
}

void main() {
  group('EconomicCycle.resolve', () {
    test('matches run exactly when every player is solvent', () {
      final state = initialize(seed: 2026, players: playersForCount(4));
      final resolved = EconomicCycle.resolve(state);
      final ran = EconomicCycle.run(state);

      expect(resolved, ran);
      expect(resolved.state, ran.state);
      for (final report in resolved.reports) {
        expect(report.hadMaintenanceCrisis, isFalse);
        expect(report.maintenanceShortfall, ResourceInventory.zero());
        expect(report.liquidations, isEmpty);
        expect(report.liquidationProceeds, 0);
      }
    });

    test('liquidates the costliest upkeep building to cover a shortfall', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 0),
          ),
          playerState('p1', FactionId.houseDravenhold),
        ],
        owners: {RegionId.verdantPlains: 'p0', RegionId.oldwood: 'p1'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 'p0-seat',
              name: 'Verdant Plains Seat',
              regionId: RegionId.verdantPlains,
              buildings: [
                Building(type: BuildingType.farm, level: 2),
                Building(type: BuildingType.lumberCamp),
                Building(type: BuildingType.ironMine),
                Building(type: BuildingType.quarry),
              ],
            ),
          ],
          RegionId.oldwood: [
            StartingDomain.createSettlement(
              playerId: 'p1',
              regionId: RegionId.oldwood,
            ),
          ],
        },
      );

      // Upkeep: Farm L2 (3) + Lumber (2) + Mine (3) + Quarry (3) = 11 CR.
      // Farm L2 invested value: 40 + 70 = 110 -> proceeds 55 CR.
      final result = EconomicCycle.resolve(state);
      final report = result.reportFor('p0');

      expect(report.hadMaintenanceCrisis, isTrue);
      expect(report.maintenanceShortfall, inventory(crown: 11));
      expect(report.liquidations, [
        const BuildingLiquidation(
          settlementId: 'p0-seat',
          buildingType: BuildingType.farm,
          buildingLevel: 2,
          proceeds: 55,
        ),
      ]);
      expect(report.liquidationProceeds, 55);
      expect(report.production, inventory(timber: 5, iron: 4, stone: 5));
      expect(report.maintenance, inventory(crown: 8));
      expect(report.marketIncome, 0);
      // 0 + 55 proceeds - 8 upkeep = 47 CR; production added as usual.
      expect(
        report.resourcesAfter,
        inventory(crown: 47, timber: 5, iron: 4, stone: 5),
      );
      expect(report.resourcesBefore, inventory());

      final settlement = result.state.settlementById('p0-seat')!;
      expect(settlement.hasBuilding(BuildingType.farm), isFalse);
      expect(settlement.buildingCount, 3);
      expect(settlement.developmentLevel, 4);
      // Lumber Camp 30 + Iron Mine 55 + Quarry 55 = 140 CR of assets remain.
      expect(settlement.assetValue, 140);
      expect(result.state.playerById('p0')!.resources, report.resourcesAfter);

      // Solvent players are processed normally.
      final p1Report = result.reportFor('p1');
      expect(p1Report.hadMaintenanceCrisis, isFalse);
      expect(result.state.playerById('p1')!.resources.crown, 98);

      for (final report in result.reports) {
        _expectReportBalanced(report, result.state);
      }

      // Original state untouched.
      expect(state.playerById('p0')!.resources, inventory(crown: 0));
      expect(
        state.settlementById('p0-seat')!.hasBuilding(BuildingType.farm),
        isTrue,
      );
    });

    test('recomputes market income and upkeep after liquidation', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 0),
          ),
        ],
        owners: {RegionId.easternCoast: 'p0', RegionId.oldwood: 'p0'},
        settlements: {
          RegionId.easternCoast: [
            Settlement(
              id: 'coast',
              name: 'Coast Seat',
              regionId: RegionId.easternCoast,
              buildings: [
                Building(type: BuildingType.farm),
                Building(type: BuildingType.market),
              ],
            ),
          ],
          RegionId.oldwood: [
            Settlement(
              id: 'wood',
              name: 'Wood Seat',
              regionId: RegionId.oldwood,
              buildings: [Building(type: BuildingType.port, level: 2)],
            ),
          ],
        },
      );

      // Upkeep: Farm 2 + Market 2 + Port L2 5 = 9 CR. No Crowns on hand.
      // Highest upkeep is Port L2 (5 CR); invested value is
      // L1 (40 + 30*2 + 15*2 = 130) + L2 (60 + 40*2 + 20*2 + 5*5 = 205) =
      // 335 -> proceeds 167 CR.
      final result = EconomicCycle.resolve(state);
      final report = result.reportFor('p0');

      expect(report.hadMaintenanceCrisis, isTrue);
      expect(report.maintenanceShortfall, inventory(crown: 9));
      expect(report.liquidations, hasLength(1));
      expect(report.liquidations.single.buildingType, BuildingType.port);
      expect(report.liquidations.single.buildingLevel, 2);
      expect(report.liquidations.single.settlementId, 'wood');
      expect(report.liquidations.single.proceeds, 167);
      expect(report.production, inventory(grain: 6));
      expect(report.maintenance, inventory(crown: 4));
      expect(report.marketIncome, 8);
      expect(report.resourcesAfter.crown, 171);
      expect(report.resourcesAfter.grain, 6);
      expect(result.state.settlementById('wood')!.buildings, isEmpty);
      expect(
        result.state.settlementById('coast')!.hasBuilding(BuildingType.market),
        isTrue,
      );

      for (final report in result.reports) {
        _expectReportBalanced(report, result.state);
      }
    });

    test('is deterministic for the same starting state', () {
      final state = customState(
        players: [
          playerState(
            'p0',
            FactionId.houseValtherion,
            resources: inventory(crown: 0),
          ),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            Settlement(
              id: 'p0-seat',
              name: 'Seat',
              regionId: RegionId.verdantPlains,
              buildings: [
                Building(type: BuildingType.farm, level: 2),
                Building(type: BuildingType.ironMine),
              ],
            ),
          ],
        },
      );
      final first = EconomicCycle.resolve(state);
      final second = EconomicCycle.resolve(state);
      expect(first, second);
      // Farm L2 (upkeep 3, value 110) is sold before Iron Mine (upkeep 3,
      // value 55) because ties break on invested value.
      expect(
        first.reportFor('p0').liquidations.single.buildingType,
        BuildingType.farm,
      );
    });

    test('DomainEconomy reports projected maintenance shortfalls', () {
      final economy = EconomyCalculator.summarize([
        Settlement(
          id: 's',
          name: 'Seat',
          regionId: RegionId.verdantPlains,
          buildings: [Building(type: BuildingType.farm)],
        ),
      ]);
      expect(economy.canSustain(inventory(crown: 0)), isFalse);
      expect(
        economy.maintenanceShortfall(inventory(crown: 0)),
        inventory(crown: 2),
      );
      expect(economy.canSustain(inventory(crown: 1)), isFalse);
      expect(economy.canSustain(inventory(crown: 2)), isTrue);
      expect(
        economy.maintenanceShortfall(inventory(crown: 5)),
        ResourceInventory.zero(),
      );
      // Market income is not counted before maintenance is paid.
      final marketEconomy = EconomyCalculator.summarize([
        Settlement(
          id: 'm',
          name: 'Market Seat',
          regionId: RegionId.verdantPlains,
          buildings: [Building(type: BuildingType.market)],
        ),
      ]);
      expect(marketEconomy.canSustain(inventory(crown: 1)), isFalse);
      expect(
        marketEconomy.maintenanceShortfall(inventory(crown: 1)),
        inventory(crown: 1),
      );
    });
  });
}
