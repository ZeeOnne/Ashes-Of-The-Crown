import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

void main() {
  group('GameState turn and round state', () {
    test('starts in round 1 with the first player active', () {
      final state = initialize();

      expect(state.round, 1);
      expect(state.activePlayerIndex, 0);
      expect(state.activePlayerId, 'p0');
      expect(state.activePlayer.id, 'p0');
      expect(state.isActivePlayer('p0'), isTrue);
      expect(state.isActivePlayer('p1'), isFalse);
      expect(state.isLastPlayerOfRound, isFalse);
    });

    test('rejects invalid round numbers and active player indexes', () {
      final state = initialize();
      final world = state.world;
      final territories = state.territories;

      expect(
        () => GameState(
          seed: 1,
          difficulty: GameDifficulty.medium,
          world: world,
          players: state.players,
          territories: territories,
          round: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => GameState(
          seed: 1,
          difficulty: GameDifficulty.medium,
          world: world,
          players: state.players,
          territories: territories,
          activePlayerIndex: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => GameState(
          seed: 1,
          difficulty: GameDifficulty.medium,
          world: world,
          players: state.players,
          territories: territories,
          activePlayerIndex: 2,
        ),
        throwsArgumentError,
      );
    });

    test('copyWith replaces round and active player and keeps equality', () {
      final state = initialize();
      final next = state.copyWith(activePlayerIndex: 1, round: 3);

      expect(next.round, 3);
      expect(next.activePlayerId, 'p1');
      expect(next.isLastPlayerOfRound, isTrue);
      expect(next.players, state.players);
      expect(next.territories, state.territories);
      expect(next == state, isFalse);
      expect(
        next.copyWith(activePlayerIndex: 0, round: 1),
        state,
        reason: 'copyWith restores the original state exactly',
      );
    });
  });

  group('TurnManager.endTurn', () {
    test('advances through players in configured turn order', () {
      final initial = initialize(players: playersForCount(3));

      final first = TurnManager.endTurn(initial);
      expect(first.roundAdvanced, isFalse);
      expect(first.cycleResult, isNull);
      expect(first.endedPlayerId, 'p0');
      expect(first.nextPlayerId, 'p1');
      expect(first.completedRound, 1);
      expect(first.state.round, 1);
      expect(first.state.activePlayerId, 'p1');
      expect(first.state.activePlayerIndex, 1);
      expect(first.state.players, initial.players);
      expect(first.state.territories, initial.territories);

      final second = TurnManager.endTurn(first.state);
      expect(second.roundAdvanced, isFalse);
      expect(second.endedPlayerId, 'p1');
      expect(second.nextPlayerId, 'p2');
      expect(second.state.activePlayerId, 'p2');
      expect(second.state.isLastPlayerOfRound, isTrue);

      final third = TurnManager.endTurn(second.state);
      expect(third.roundAdvanced, isTrue);
      expect(third.endedPlayerId, 'p2');
      expect(third.nextPlayerId, 'p0');
      expect(third.completedRound, 1);
      expect(third.state.round, 2);
      expect(third.state.activePlayerId, 'p0');
      expect(third.state.activePlayerIndex, 0);
    });

    test('last turn of the round resolves the economic cycle for all', () {
      final initial = initialize();
      final afterP0 = TurnManager.endTurn(initial);
      final result = TurnManager.endTurn(afterP0.state);

      expect(result.roundAdvanced, isTrue);
      expect(result.state.round, 2);
      expect(result.nextPlayerId, 'p0');

      final cycle = result.cycleResult!;
      expect(cycle.reports.map((report) => report.playerId), ['p0', 'p1']);
      expect(cycle.state, EconomicCycle.run(afterP0.state).state);
      for (final report in cycle.reports) {
        expect(
          report,
          EconomicCycle.run(afterP0.state).reportFor(report.playerId),
        );
      }
      expect(result.state.activePlayerIndex, 0);
      // The round-end pipeline records an economic report per player.
      expect(result.state.economicState.reports, hasLength(2));

      for (final player in result.state.players) {
        expect(player.resources.crown, 98);
        expect(player.resources.grain, 56);
        expect(player.resources.timber, 40);
        expect(player.resources.iron, 30);
        expect(player.resources.stone, 30);
        expect(player.resources.luxuryGoods, 10);
        expect(player.resources.influence, 20);
      }

      // The original state is immutable.
      expect(initial.round, 1);
      expect(initial.activePlayerId, 'p0');
      expect(initial.playerById('p0')!.resources, StartingEconomy.standard);
    });

    test('multiple rounds run deterministically and repeatably', () {
      List<GameState> playTwoRounds() {
        var state = initialize(seed: 424242, players: playersForCount(4));
        for (var round = 0; round < 2; round++) {
          for (var turn = 0; turn < 4; turn++) {
            final result = TurnManager.endTurn(state);
            if (turn < 3) {
              expect(result.roundAdvanced, isFalse);
              expect(result.cycleResult, isNull);
            } else {
              expect(result.roundAdvanced, isTrue);
              expect(result.cycleResult, isNotNull);
            }
            state = result.state;
          }
        }
        return [state];
      }

      final first = playTwoRounds();
      final second = playTwoRounds();
      final state = first.single;

      expect(state, second.single);
      expect(state.round, 3);
      expect(state.activePlayerId, 'p0');
      for (final player in state.players) {
        expect(player.resources.crown, 96);
        expect(player.resources.grain, 62);
      }
    });

    test('eight players advance in turn order and close the round', () {
      final initial = initialize(players: playersForCount(8));
      final seen = <String>[];
      var state = initial;
      for (var turn = 0; turn < 8; turn++) {
        seen.add(state.activePlayerId);
        final result = TurnManager.endTurn(state);
        expect(result.roundAdvanced, turn == 7);
        state = result.state;
      }
      expect(seen, [for (var i = 0; i < 8; i++) 'p$i']);
      expect(state.round, 2);
      expect(state.activePlayerId, 'p0');
    });

    test('a single-player state still closes the round', () {
      final initial = customState(
        owners: {RegionId.verdantPlains: 'p0'},
        settlements: {
          RegionId.verdantPlains: [
            StartingDomain.createSettlement(
              playerId: 'p0',
              regionId: RegionId.verdantPlains,
            ),
          ],
        },
      );
      final result = TurnManager.endTurn(initial);

      expect(result.roundAdvanced, isTrue);
      expect(result.state.round, 2);
      expect(result.state.activePlayerId, 'p0');
      expect(result.cycleResult!.reports, hasLength(1));
    });

    test('uses construction made during the round in the cycle', () {
      final initial = initialize();
      final built = ConstructionRules.constructBuilding(
        initial,
        playerId: 'p0',
        settlementId: 'p0-seat',
        type: BuildingType.market,
      );
      final afterP0 = TurnManager.endTurn(built);
      final result = TurnManager.endTurn(afterP0.state);

      final report = result.cycleResult!.reportFor('p0');
      expect(report.marketIncome, 8);
      // 70 CR after building - 4 upkeep + 8 market income = 74.
      expect(report.resourcesAfter.crown, 74);
      expect(report.resourcesAfter.grain, 56);
      final p1Report = result.cycleResult!.reportFor('p1');
      expect(p1Report.resourcesAfter.crown, 98);
    });

    test('resolves a maintenance crisis at the end of the round', () {
      final insolventPlayer = playerState(
        'p0',
        FactionId.houseValtherion,
        resources: inventory(),
      );
      final distressed = customState(
        players: [
          insolventPlayer,
          playerState('p1', FactionId.houseDravenhold),
        ],
        owners: {RegionId.verdantPlains: 'p0'},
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
        },
      );
      final initial = distressed.copyWith(activePlayerIndex: 1);
      final result = TurnManager.endTurn(initial);

      expect(result.roundAdvanced, isTrue);
      final report = result.cycleResult!.reportFor('p0');
      expect(report.hadMaintenanceCrisis, isTrue);
      expect(report.maintenanceShortfall, inventory(crown: 11));
      expect(report.liquidations, hasLength(1));
      expect(
        report.liquidations.single,
        const BuildingLiquidation(
          settlementId: 'p0-seat',
          buildingType: BuildingType.farm,
          buildingLevel: 2,
          proceeds: 55,
        ),
      );
      final p0 = result.state.playerById('p0')!;
      expect(p0.resources.crown, 47);
      expect(p0.resources.grain, 0);
      expect(p0.resources.timber, 5);
      expect(p0.resources.iron, 4);
      expect(p0.resources.stone, 5);
      expect(
        result.state.settlementById('p0-seat')!.hasBuilding(BuildingType.farm),
        isFalse,
      );
      final p1Report = result.cycleResult!.reportFor('p1');
      expect(p1Report.hadMaintenanceCrisis, isFalse);
      // p1 owns no settlements in this custom state, so no upkeep is due.
      expect(result.state.playerById('p1')!.resources.crown, 100);
    });
  });
}
