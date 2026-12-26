import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

GameState _freshState() {
  return GameInitializer.initialize(
    GameConfiguration(
      seed: 2026,
      difficulty: GameDifficulty.medium,
      players: const [
        PlayerProfile(
          id: 'alice',
          displayName: 'Alice',
          factionId: FactionId.houseValtherion,
        ),
        PlayerProfile(
          id: 'bob',
          displayName: 'Bob',
          factionId: FactionId.houseDravenhold,
        ),
      ],
    ),
  );
}

void main() {
  group('GameController actions', () {
    test('constructs a building through the engine and notifies', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      final settlement = controller.activeDomain.settlements.single;
      final result = controller.constructBuilding(
        playerId: 'alice',
        settlementId: settlement.id,
        type: BuildingType.lumberCamp,
      );

      expect(result.succeeded, isTrue);
      expect(result.constructionError, isNull);
      expect(result.message, contains('Lumber Camp constructed'));
      expect(notifications, 1);
      final updated = controller.state.settlementById(settlement.id)!;
      expect(updated.hasBuilding(BuildingType.lumberCamp), isTrue);
      expect(controller.state.playerById('alice')!.resources.crown, 80);
      expect(controller.state.playerById('alice')!.resources.stone, 25);
      expect(controller.lastResult, same(result));
      expect(controller.activePlayer.id, 'alice');
    });

    test('rejected construction leaves state unchanged and reports reason', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      final before = controller.state;
      final settlementId = controller.activeDomain.settlements.single.id;
      var notifications = 0;
      controller.addListener(() => notifications++);

      final duplicate = controller.constructBuilding(
        playerId: 'alice',
        settlementId: settlementId,
        type: BuildingType.farm,
      );
      expect(duplicate.succeeded, isFalse);
      expect(
        duplicate.constructionError,
        ConstructionError.buildingAlreadyExists,
      );
      expect(identical(controller.state, before), isTrue);
      expect(notifications, 1);

      final wrongPlayer = controller.constructBuilding(
        playerId: 'bob',
        settlementId: settlementId,
        type: BuildingType.lumberCamp,
      );
      expect(wrongPlayer.succeeded, isFalse);
      expect(wrongPlayer.commandError, GameCommandError.notActivePlayer);
      expect(identical(controller.state, before), isTrue);
      expect(
        controller.state.settlementById(settlementId)!.buildings,
        hasLength(1),
      );
    });

    test('upgrade respects development requirements and then succeeds', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      final settlementId = controller.activeDomain.settlements.single.id;
      final before = controller.state;

      final blocked = controller.upgradeBuilding(
        playerId: 'alice',
        settlementId: settlementId,
        type: BuildingType.farm,
      );
      expect(blocked.succeeded, isFalse);
      expect(blocked.constructionError, ConstructionError.requirementsNotMet);
      expect(identical(controller.state, before), isTrue);

      final built = controller.constructBuilding(
        playerId: 'alice',
        settlementId: settlementId,
        type: BuildingType.lumberCamp,
      );
      expect(built.succeeded, isTrue);

      final upgraded = controller.upgradeBuilding(
        playerId: 'alice',
        settlementId: settlementId,
        type: BuildingType.farm,
      );
      expect(upgraded.succeeded, isTrue);
      expect(upgraded.message, contains('level 2'));
      final settlement = controller.state.settlementById(settlementId)!;
      expect(settlement.levelOf(BuildingType.farm), 2);
      final resources = controller.state.playerById('alice')!.resources;
      expect(resources.crown, 50); // 100 - 20 - 30
      expect(resources.timber, 25); // 40 - 15
      expect(resources.stone, 20); // 30 - 5 - 5
    });

    test('ids and names of building types round-trip through the message', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      final settlementId = controller.activeDomain.settlements.single.id;

      final result = controller.constructBuilding(
        playerId: 'alice',
        settlementId: settlementId,
        type: BuildingType.quarry,
      );
      expect(result.succeeded, isTrue);
      expect(
        result.message,
        'Quarry constructed in ${controller.state.settlementById(settlementId)!.name}.',
      );
    });
  });

  group('GameController turns and economy', () {
    test('turn order advances and the final turn resolves the round', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      final first = controller.endTurn(playerId: 'alice');
      expect(first.succeeded, isTrue);
      expect(first.roundSummary, isNull);
      expect(controller.state.round, 1);
      expect(controller.state.activePlayerIndex, 1);
      expect(controller.activePlayer.id, 'bob');
      expect(controller.activeDomain.playerId, 'bob');
      expect(first.message, contains('Bob'));
      expect(notifications, 1);

      final second = controller.endTurn(playerId: 'bob');
      expect(second.succeeded, isTrue);
      expect(second.roundSummary, isNotNull);
      expect(controller.state.round, 2);
      expect(controller.state.activePlayerIndex, 0);
      expect(controller.activePlayer.id, 'alice');
      expect(controller.lastRoundSummary, same(second.roundSummary));
      expect(notifications, 2);

      final summary = second.roundSummary!;
      expect(summary.completedRound, 1);
      expect(summary.nextRound, 2);
      expect(summary.nextPlayerId, 'alice');
      expect(summary.nextPlayerName, 'Alice');
      expect(summary.players.map((player) => player.playerName), [
        'Alice',
        'Bob',
      ]);
      expect(summary.hasMaintenanceCrisis, isFalse);
      for (final player in summary.players) {
        expect(player.report.production[ResourceType.grain], 6);
        expect(player.report.maintenance[ResourceType.crown], 2);
        expect(player.report.resourcesAfter[ResourceType.crown], 98);
        expect(player.report.resourcesAfter[ResourceType.grain], 56);
        expect(player.report.hadMaintenanceCrisis, isFalse);
      }

      // State matches the reports.
      expect(controller.state.playerById('alice')!.resources.crown, 98);
      expect(controller.state.playerById('bob')!.resources.grain, 56);
    });

    test('ending another player\'s turn is rejected without changes', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      final before = controller.state;

      final result = controller.endTurn(playerId: 'bob');
      expect(result.succeeded, isFalse);
      expect(result.commandError, GameCommandError.notActivePlayer);
      expect(identical(controller.state, before), isTrue);
      expect(controller.activePlayer.id, 'alice');
    });

    test('construction during the round is reflected in the cycle report', () {
      final controller = GameController(_freshState());
      addTearDown(controller.dispose);
      final settlementId = controller.activeDomain.settlements.single.id;

      expect(
        controller
            .constructBuilding(
              playerId: 'alice',
              settlementId: settlementId,
              type: BuildingType.lumberCamp,
            )
            .succeeded,
        isTrue,
      );
      controller.endTurn(playerId: 'alice');
      final result = controller.endTurn(playerId: 'bob');

      final alice = result.roundSummary!.players.first.report;
      expect(alice.production[ResourceType.grain], 6);
      expect(alice.production[ResourceType.timber], 5);
      expect(alice.maintenance[ResourceType.crown], 4);
      expect(alice.resourcesAfter[ResourceType.crown], 76);
      expect(alice.resourcesAfter[ResourceType.timber], 45);
      expect(alice.resourcesAfter[ResourceType.stone], 25);
      expect(result.message, contains('Round 1 is complete'));
      expect(result.message, contains('Round 2 begins with Alice'));
    });

    test('maintenance crisis is resolved and exposed through the summary', () {
      final state = _freshState();
      final broke = state.copyWith(
        players: [
          state
              .playerById('alice')!
              .copyWith(resources: ResourceInventory.zero()),
          state.playerById('bob')!,
        ],
      );
      final controller = GameController(broke);
      addTearDown(controller.dispose);

      controller.endTurn(playerId: 'alice');
      final result = controller.endTurn(playerId: 'bob');
      final summary = result.roundSummary!;
      expect(summary.hasMaintenanceCrisis, isTrue);

      final alice = summary.players.first.report;
      expect(alice.hadMaintenanceCrisis, isTrue);
      expect(alice.maintenanceShortfall[ResourceType.crown], 2);
      expect(alice.liquidations, hasLength(1));
      expect(alice.liquidations.single.buildingType, BuildingType.farm);
      expect(alice.liquidations.single.proceeds, greaterThan(0));
      expect(alice.resourcesAfter.crown, alice.liquidations.single.proceeds);
      expect(alice.resourcesAfter[ResourceType.crown], greaterThanOrEqualTo(0));

      final bob = summary.players[1].report;
      expect(bob.hadMaintenanceCrisis, isFalse);
      expect(bob.resourcesAfter.crown, 98);

      final aliceSettlement = controller.state
          .settlementsOwnedBy('alice')
          .single;
      expect(aliceSettlement.hasBuilding(BuildingType.farm), isFalse);
      expect(bob.hadMaintenanceCrisis, isFalse);
    });
  });
}
