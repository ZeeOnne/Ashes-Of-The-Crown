import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/new_game/application/new_game_controller.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../game_engine/support/engine_test_helpers.dart';

const _names = ['Alice', 'Bob', 'Cara', 'Dani', 'Eli', 'Fay', 'Gus', 'Hana'];

GameState _game({int count = 3, int seed = 2026}) {
  return GameInitializer.initialize(
    GameConfiguration(
      seed: seed,
      difficulty: GameDifficulty.medium,
      players: [
        for (var i = 0; i < count; i++)
          PlayerProfile(
            id: 'p${i + 1}',
            displayName: _names[i],
            factionId: FactionId.values[i],
          ),
      ],
    ),
  );
}

void _expectReportBalanced(EconomicCycleReport report) {
  final recomputed = report.resourcesBefore
      .add(report.production)
      .add(inventory(crown: report.liquidationProceeds))
      .subtract(report.maintenance)
      .add(inventory(crown: report.marketIncome));

  expect(
    recomputed,
    report.resourcesAfter,
    reason: 'report for ${report.playerId} balances',
  );
  expect(report.resourcesAfter.totalUnits, greaterThanOrEqualTo(0));
  for (final type in ResourceType.values) {
    expect(report.resourcesAfter[type], greaterThanOrEqualTo(0));
  }
}

void _expectReportsMatchState(RoundSummary summary, GameState state) {
  expect(summary.players, hasLength(state.playerCount));
  expect(summary.players.map((player) => player.playerId), [
    for (final player in state.players) player.id,
  ]);
  for (final entry in summary.players) {
    final player = state.playerById(entry.playerId)!;
    expect(entry.playerName, player.displayName);
    expect(entry.factionName, player.faction.name);
    expect(entry.report.resourcesAfter, player.resources);
    _expectReportBalanced(entry.report);
  }
}

void main() {
  group('complete local hot-seat gameplay flow', () {
    test(
      'new game, manage, end three turns, resolve round, return to first',
      () async {
        final controller = GameController(_game(count: 3));
        addTearDown(controller.dispose);

        expect(controller.round, 1);
        expect(controller.activePlayer.id, 'p1');
        expect(controller.activePlayer.displayName, 'Alice');

        final aliceSeat = controller.activeDomain.settlements.single.id;
        final built = controller.constructBuilding(
          playerId: 'p1',
          settlementId: aliceSeat,
          type: BuildingType.lumberCamp,
        );
        expect(built.succeeded, isTrue);
        expect(built.message, contains('Lumber Camp constructed'));

        final bobBefore = controller.state.playerById('p2')!;
        final caraBefore = controller.state.playerById('p3')!;

        final toBob = controller.endTurn(playerId: 'p1');
        expect(toBob.succeeded, isTrue);
        expect(toBob.roundSummary, isNull);
        expect(controller.round, 1);
        expect(controller.activePlayer.id, 'p2');
        expect(controller.state.playerById('p2'), bobBefore);
        expect(controller.state.playerById('p3'), caraBefore);

        final toCara = controller.endTurn(playerId: 'p2');
        expect(toCara.succeeded, isTrue);
        expect(toCara.roundSummary, isNull);
        expect(controller.round, 1);
        expect(controller.activePlayer.id, 'p3');

        final beforeFinal = controller.state;
        final finalTurn = controller.endTurn(playerId: 'p3');
        expect(finalTurn.succeeded, isTrue);

        final summary = finalTurn.roundSummary!;
        expect(summary.completedRound, 1);
        expect(summary.nextRound, 2);
        expect(summary.nextPlayerId, 'p1');
        expect(summary.nextPlayerName, 'Alice');
        expect(summary.hasMaintenanceCrisis, isFalse);
        _expectReportsMatchState(summary, controller.state);

        final alice = summary.players.first.report;
        expect(alice.production[ResourceType.grain], 6);
        expect(alice.production[ResourceType.timber], 5);
        expect(alice.maintenance[ResourceType.crown], 4);
        expect(alice.resourcesAfter[ResourceType.crown], 76);
        expect(alice.resourcesAfter[ResourceType.grain], 56);
        expect(alice.resourcesAfter[ResourceType.timber], 45);
        expect(alice.resourcesAfter[ResourceType.stone], 25);

        final bob = summary.players[1].report;
        expect(bob.resourcesAfter[ResourceType.crown], 98);
        expect(bob.resourcesAfter[ResourceType.grain], 56);

        final cara = summary.players[2].report;
        expect(cara.resourcesAfter[ResourceType.crown], 98);
        expect(cara.resourcesAfter[ResourceType.grain], 56);

        final cycle = EconomicCycle.run(beforeFinal);
        expect(
          controller.state.playerById('p1')!.resources,
          cycle.reports.singleWhere((r) => r.playerId == 'p1').resourcesAfter,
        );
        // The round-end pipeline records an economic report per player.
        expect(controller.state.economicState.reports, hasLength(3));
        expect(controller.activePlayer.id, 'p1');
        expect(controller.state.round, 2);
        expect(controller.state.activePlayerIndex, 0);

        final aliceSeatAfterRound = controller.state
            .settlementsOwnedBy('p1')
            .single
            .id;
        expect(
          controller
              .upgradeBuilding(
                playerId: 'p1',
                settlementId: aliceSeatAfterRound,
                type: BuildingType.farm,
              )
              .succeeded,
          isTrue,
        );

        final bobSeat = controller.state.settlementsOwnedBy('p2').single.id;
        final blocked = controller.constructBuilding(
          playerId: 'p2',
          settlementId: bobSeat,
          type: BuildingType.lumberCamp,
        );
        expect(blocked.succeeded, isFalse);
        expect(blocked.commandError, GameCommandError.notActivePlayer);
        expect(
          identical(controller.state, EconomicCycle.run(beforeFinal).state),
          isFalse,
        );
        expect(controller.activePlayer.id, 'p1');
        expect(
          controller.state
              .settlementsOwnedBy('p2')
              .single
              .hasBuilding(BuildingType.lumberCamp),
          isFalse,
        );
      },
    );

    test(
      'ending turns announces the incoming ruler and keeps the round open',
      () async {
        final controller = GameController(_game(count: 2));
        addTearDown(controller.dispose);

        final first = controller.endTurn(playerId: 'p1');
        expect(first.succeeded, isTrue);
        expect(first.roundSummary, isNull);
        expect(controller.activePlayer.id, 'p2');
        expect(controller.activePlayer.displayName, 'Bob');
        expect(controller.round, 1);
        expect(controller.lastRoundSummary, isNull);
        expect(controller.lastResult!.message, contains('Bob'));
        expect(controller.lastResult!.message, contains('active'));
      },
    );

    test('out-of-turn actions leave the active state and round untouched', () {
      final controller = GameController(_game(count: 3));
      addTearDown(controller.dispose);
      final before = controller.state;

      final bobSeat = controller.state.settlementsOwnedBy('p2').single.id;
      final construct = controller.constructBuilding(
        playerId: 'p2',
        settlementId: bobSeat,
        type: BuildingType.lumberCamp,
      );
      expect(construct.succeeded, isFalse);
      expect(construct.commandError, GameCommandError.notActivePlayer);
      expect(identical(controller.state, before), isTrue);
      expect(controller.activePlayer.id, 'p1');
      expect(controller.lastResult, same(construct));

      final end = controller.endTurn(playerId: 'p2');
      expect(end.succeeded, isFalse);
      expect(end.commandError, GameCommandError.notActivePlayer);
      expect(identical(controller.state, before), isTrue);
      expect(controller.activePlayer.id, 'p1');
      expect(controller.round, 1);
      expect(controller.lastRoundSummary, isNull);
      expect(controller.lastResult, same(end));

      // The active ruler can still act, and the out-of-turn lock persists.
      final aliceSeat = controller.state.settlementsOwnedBy('p1').single.id;
      expect(
        controller
            .constructBuilding(
              playerId: 'p1',
              settlementId: aliceSeat,
              type: BuildingType.lumberCamp,
            )
            .succeeded,
        isTrue,
      );
      final afterAlice = controller.state;
      expect(identical(controller.state, before), isFalse);

      final stillBlocked = controller.constructBuilding(
        playerId: 'p2',
        settlementId: bobSeat,
        type: BuildingType.lumberCamp,
      );
      expect(stillBlocked.succeeded, isFalse);
      expect(stillBlocked.commandError, GameCommandError.notActivePlayer);
      expect(identical(controller.state, afterAlice), isTrue);
    });

    test('failed operations never partially modify the game state', () {
      final base = _game(count: 3);
      final broke = base.copyWith(
        players: [
          base.playerById('p1')!.copyWith(resources: ResourceInventory.zero()),
          base.playerById('p2')!,
          base.playerById('p3')!,
        ],
      );
      final controller = GameController(broke);
      addTearDown(controller.dispose);
      final before = controller.state;
      final seat = controller.state.settlementsOwnedBy('p1').single.id;

      final construct = controller.constructBuilding(
        playerId: 'p1',
        settlementId: seat,
        type: BuildingType.lumberCamp,
      );
      expect(construct.succeeded, isFalse);
      expect(
        construct.constructionError,
        ConstructionError.insufficientResources,
      );
      expect(identical(controller.state, before), isTrue);
      expect(controller.lastResult, same(construct));

      final upgrade = controller.upgradeBuilding(
        playerId: 'p1',
        settlementId: seat,
        type: BuildingType.farm,
      );
      expect(upgrade.succeeded, isFalse);
      expect(upgrade.constructionError, ConstructionError.requirementsNotMet);
      expect(identical(controller.state, before), isTrue);
      expect(
        controller.state.playerById('p1')!.resources,
        ResourceInventory.zero(),
      );

      final healthy = GameController(base);
      addTearDown(healthy.dispose);
      expect(
        healthy
            .constructBuilding(
              playerId: 'p1',
              settlementId: healthy.state.settlementsOwnedBy('p1').single.id,
              type: BuildingType.lumberCamp,
            )
            .succeeded,
        isTrue,
      );
      expect(healthy.state.playerById('p1')!.resources.crown, 80);
    });

    test(
      'a maintenance crisis resolves, is reported accurately, and advances',
      () async {
        final base = _game(count: 2);
        final broke = base.copyWith(
          players: [
            base
                .playerById('p1')!
                .copyWith(resources: ResourceInventory.zero()),
            base.playerById('p2')!,
          ],
        );
        final controller = GameController(broke);
        addTearDown(controller.dispose);

        expect(controller.endTurn(playerId: 'p1').succeeded, isTrue);
        final beforeFinal = controller.state;
        expect(controller.activePlayer.id, 'p2');

        final result = controller.endTurn(playerId: 'p2');
        expect(result.succeeded, isTrue);
        final summary = result.roundSummary!;
        expect(summary.hasMaintenanceCrisis, isTrue);
        _expectReportsMatchState(summary, controller.state);

        final alice = summary.players.first.report;
        expect(alice.hadMaintenanceCrisis, isTrue);
        expect(alice.maintenanceShortfall[ResourceType.crown], 2);
        expect(alice.liquidations, hasLength(1));
        expect(alice.liquidations.single.buildingType, BuildingType.farm);
        expect(alice.liquidations.single.proceeds, greaterThan(0));
        expect(
          alice.resourcesAfter[ResourceType.crown],
          alice.liquidations.single.proceeds,
        );
        expect(
          alice.resourcesAfter,
          controller.state.playerById('p1')!.resources,
        );

        final bob = summary.players.last.report;
        expect(bob.hadMaintenanceCrisis, isFalse);
        expect(bob.liquidations, isEmpty);
        expect(bob.resourcesAfter[ResourceType.crown], 98);
        expect(
          bob.resourcesAfter,
          controller.state.playerById('p2')!.resources,
        );

        expect(
          controller.state
              .settlementsOwnedBy('p1')
              .single
              .hasBuilding(BuildingType.farm),
          isFalse,
        );
        expect(controller.state.round, 2);
        expect(controller.activePlayer.id, 'p1');
        expect(
          beforeFinal.playerById('p1')!.resources,
          ResourceInventory.zero(),
        );
        expect(base.playerById('p1')!.resources, StartingEconomy.standard);
        expect(broke.playerById('p1')!.resources, ResourceInventory.zero());
      },
    );

    test('multiple rounds advance in order and every report balances', () {
      final controller = GameController(_game(count: 3));
      addTearDown(controller.dispose);

      for (var round = 1; round <= 2; round++) {
        final beforeRound = controller.state;
        for (var turn = 0; turn < 3; turn++) {
          final result = controller.endTurn(
            playerId: controller.activePlayer.id,
          );
          expect(result.succeeded, isTrue);
          if (turn < 2) {
            expect(result.roundSummary, isNull);
            expect(controller.round, round);
          }
        }

        final summary = controller.lastRoundSummary!;
        expect(summary.completedRound, round);
        expect(summary.nextRound, round + 1);
        expect(summary.nextPlayerId, 'p1');
        expect(controller.state.round, round + 1);
        expect(controller.activePlayer.id, 'p1');
        _expectReportsMatchState(summary, controller.state);
        final cycle = EconomicCycle.run(beforeRound);
        expect(
          controller.state.playerById('p1')!.resources,
          cycle.reports.singleWhere((r) => r.playerId == 'p1').resourcesAfter,
        );
        // The round-end pipeline records an economic report per player.
        expect(controller.state.economicState.reports, hasLength(3));
        expect(controller.state.round, round + 1);
        expect(controller.state.activePlayerIndex, 0);
      }

      expect(controller.state.round, 3);
      expect(controller.activePlayer.id, 'p1');
    });

    test('every supported player count completes a round in turn order', () {
      final controllers = <GameController>[];
      addTearDown(() {
        for (final controller in controllers) {
          controller.dispose();
        }
      });

      for (final count in [2, 3, 4, 5, 6, 7, 8]) {
        final controller = GameController(_game(count: count));
        controllers.add(controller);

        final seen = <String>[];
        GameCommandResult? last;
        for (var turn = 0; turn < count; turn++) {
          seen.add(controller.activePlayer.id);
          last = controller.endTurn(playerId: controller.activePlayer.id);
          expect(last.succeeded, isTrue, reason: 'count $count turn $turn');
          if (turn < count - 1) {
            expect(last.roundSummary, isNull);
            expect(controller.round, 1);
          }
        }

        expect(seen, [for (var i = 0; i < count; i++) 'p${i + 1}']);
        final summary = last!.roundSummary!;
        expect(summary.completedRound, 1);
        expect(summary.nextRound, 2);
        expect(summary.nextPlayerId, 'p1');
        expect(summary.players, hasLength(count));
        expect(summary.players.map((player) => player.playerId), [
          for (var i = 0; i < count; i++) 'p${i + 1}',
        ]);
        _expectReportsMatchState(summary, controller.state);
        expect(controller.state.round, 2);
        expect(controller.state.activePlayer.id, 'p1');
      }
    });

    test('New Game accepts every supported count and completes a round', () {
      final gameControllers = <GameController>[];
      addTearDown(() {
        for (final controller in gameControllers) {
          controller.dispose();
        }
      });

      for (final count in [2, 3, 4, 5, 6, 7, 8]) {
        final setup = NewGameController();
        addTearDown(setup.dispose);
        expect(setup.setPlayerCount(count), isTrue, reason: 'count $count');

        final state = setup.startGame()!;
        expect(state.players, hasLength(count));
        expect(
          state.players.map((player) => player.factionId).toSet(),
          hasLength(count),
        );
        expect(state.activePlayer.id, 'p1');
        expect(state.round, 1);

        final game = GameController(state);
        gameControllers.add(game);

        final seen = <String>[];
        for (var turn = 0; turn < count; turn++) {
          seen.add(game.activePlayer.id);
          final result = game.endTurn(playerId: game.activePlayer.id);
          expect(result.succeeded, isTrue, reason: 'count $count turn $turn');
          if (turn < count - 1) {
            expect(result.roundSummary, isNull);
          }
        }

        expect(seen, [for (var i = 0; i < count; i++) 'p${i + 1}']);
        expect(game.state.round, 2);
        expect(game.state.activePlayer.id, 'p1');
        expect(game.lastRoundSummary, isNotNull);
        expect(game.lastRoundSummary!.players, hasLength(count));
        _expectReportsMatchState(game.lastRoundSummary!, game.state);
      }
    });
  });
}
