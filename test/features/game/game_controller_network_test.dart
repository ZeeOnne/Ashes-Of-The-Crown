import 'dart:async';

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
  group('GameController networked mode', () {
    test(
      'adopts authoritative updates and forwards local commands only',
      () async {
        final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
        addTearDown(events.close);
        final submitted = <GameCommandRequest>[];
        var shutdownCalls = 0;
        final controller = GameController.networked(
          initialState: _freshState(),
          localPlayerId: 'bob',
          events: events.stream,
          submitCommand: (request) async {
            submitted.add(request);
            return const MultiplayerOperationResult.accepted('Host accepted.');
          },
          shutdown: () async => shutdownCalls++,
        );

        expect(controller.isNetworked, isTrue);
        expect(controller.controlledPlayerId, 'bob');
        expect(controller.controlledPlayer.displayName, 'Bob');
        expect(controller.activePlayer.id, 'alice');
        expect(controller.isMyTurn, isFalse);
        expect(controller.controlledDomain.settlements, isNotEmpty);

        final bobSettlement = controller.controlledDomain.settlements.single;

        // Acting while another ruler is active is rejected without sending.
        final early = await controller.endTurnAsync(playerId: 'bob');
        expect(early.succeeded, isFalse);
        expect(early.message, contains('It is not your turn yet'));
        expect(submitted, isEmpty);

        // Acting for another ruler is rejected locally.
        final impersonated = await controller.constructBuildingAsync(
          playerId: 'alice',
          settlementId: controller.state
              .domainOf('alice')
              .settlements
              .single
              .id,
          type: BuildingType.lumberCamp,
        );
        expect(impersonated.succeeded, isFalse);
        expect(
          impersonated.message,
          'You can only issue commands for your own realm.',
        );
        expect(submitted, isEmpty);

        // The host broadcasts that Bob's turn has begun.
        final bobTurn = controller.state.copyWith(activePlayerIndex: 1);
        events.add(GameUpdatedEvent(bobTurn));
        expect(controller.isMyTurn, isTrue);
        expect(controller.activePlayer.id, 'bob');
        expect(
          controller.controlledDomain.settlements.single.id,
          bobSettlement.id,
        );

        // Commands are serialized as intent requests; state only changes when
        // the host broadcasts the authoritative snapshot.
        final before = controller.state;
        final construct = await controller.constructBuildingAsync(
          playerId: 'bob',
          settlementId: bobSettlement.id,
          type: BuildingType.lumberCamp,
        );
        expect(construct.succeeded, isTrue);
        expect(construct.message, 'Host accepted.');
        expect(submitted, hasLength(1));
        expect(submitted.single.kind, GameCommandKind.constructBuilding);
        final constructPayload =
            submitted.single.payload as ConstructBuildingPayload;
        expect(constructPayload.settlementId, bobSettlement.id);
        expect(constructPayload.buildingType, BuildingType.lumberCamp);
        expect(identical(controller.state, before), isTrue);

        final update = GameCommands.constructBuilding(
          bobTurn,
          playerId: 'bob',
          settlementId: bobSettlement.id,
          type: BuildingType.lumberCamp,
        );
        events.add(GameUpdatedEvent(update));
        expect(
          controller.state
              .settlementById(bobSettlement.id)!
              .hasBuilding(BuildingType.lumberCamp),
          isTrue,
        );

        final upgrade = await controller.upgradeBuildingAsync(
          playerId: 'bob',
          settlementId: bobSettlement.id,
          type: BuildingType.lumberCamp,
        );
        expect(upgrade.succeeded, isTrue);
        expect(submitted.last.kind, GameCommandKind.upgradeBuilding);
        final upgradePayload = submitted.last.payload as UpgradeBuildingPayload;
        expect(upgradePayload.buildingType, BuildingType.lumberCamp);

        final ended = await controller.endTurnAsync(playerId: 'bob');
        expect(ended.succeeded, isTrue);
        expect(submitted.last.kind, GameCommandKind.endTurn);
        expect(submitted.last.payload, isA<EndTurnPayload>());

        // Host rejections and connection errors surface as notices.
        final rejecting = GameController.networked(
          initialState: bobTurn,
          localPlayerId: 'bob',
          events: const Stream<MultiplayerEvent>.empty(),
          submitCommand: (_) async =>
              MultiplayerOperationResult.rejectedMessage(
                NetworkErrorCode.invalidAction,
                'Not enough resources.',
              ),
        );
        addTearDown(rejecting.dispose);
        final rejected = await rejecting.endTurnAsync(playerId: 'bob');
        expect(rejected.succeeded, isFalse);
        expect(rejected.message, 'Not enough resources.');
        expect(identical(rejecting.state, bobTurn), isTrue);

        events.add(
          const MultiplayerErrorEvent(
            NetworkError(
              NetworkErrorCode.connectionLost,
              'Connection dropped.',
            ),
          ),
        );
        expect(controller.networkError, 'Connection dropped.');

        events.add(
          const SessionEndedEvent(
            message: 'The host closed the game.',
            byHost: true,
            connectionLost: false,
          ),
        );
        expect(controller.sessionEndedMessage, 'The host closed the game.');

        controller.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(shutdownCalls, 1);
        expect(events.hasListener, isFalse);
      },
    );

    test('rejects a second command while one is in flight', () async {
      final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
      addTearDown(events.close);
      final state = _freshState().copyWith(activePlayerIndex: 0);
      final gate = Completer<MultiplayerOperationResult>();
      var calls = 0;
      final controller = GameController.networked(
        initialState: state,
        localPlayerId: 'alice',
        events: events.stream,
        submitCommand: (request) {
          calls++;
          return gate.future;
        },
      );
      addTearDown(controller.dispose);

      final first = controller.endTurnAsync(playerId: 'alice');
      await Future<void>.delayed(Duration.zero);
      expect(controller.isSubmitting, isTrue);
      expect(calls, 1);

      final second = await controller.endTurnAsync(playerId: 'alice');
      expect(second.succeeded, isFalse);
      expect(second.message, 'A command is already being processed.');
      expect(calls, 1);

      gate.complete(const MultiplayerOperationResult.accepted('Done.'));
      final result = await first;
      expect(result.succeeded, isTrue);
      expect(controller.isSubmitting, isFalse);
    });
  });

  group('GameController async API in local hot-seat mode', () {
    test(
      'async wrappers apply local rules and return the round summary',
      () async {
        final controller = GameController(_freshState());
        addTearDown(controller.dispose);

        final settlement = controller.activeDomain.settlements.single;
        final construct = await controller.constructBuildingAsync(
          playerId: 'alice',
          settlementId: settlement.id,
          type: BuildingType.lumberCamp,
        );
        expect(construct.succeeded, isTrue);
        expect(
          controller.state
              .settlementById(settlement.id)!
              .hasBuilding(BuildingType.lumberCamp),
          isTrue,
        );

        final aliceEnd = await controller.endTurnAsync(playerId: 'alice');
        expect(aliceEnd.succeeded, isTrue);
        expect(aliceEnd.roundSummary, isNull);
        expect(controller.state.activePlayerId, 'bob');

        final bobEnd = await controller.endTurnAsync(playerId: 'bob');
        expect(bobEnd.succeeded, isTrue);
        expect(bobEnd.roundSummary?.completedRound, 1);
        expect(controller.state.round, 2);
      },
    );
  });
}
