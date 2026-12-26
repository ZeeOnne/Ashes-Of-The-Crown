import 'dart:async';

import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

GameState _state() {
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

Future<void> _pumpGame(WidgetTester tester, GameController controller) async {
  await tester.binding.setSurfaceSize(const Size(1400, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: GamePage(controller: controller),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'networked client waits for its turn and submits commands to the host',
    (tester) async {
      final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
      addTearDown(events.close);
      final submitted = <GameCommandRequest>[];
      final controller = GameController.networked(
        initialState: _state(),
        localPlayerId: 'bob',
        events: events.stream,
        submitCommand: (request) async {
          submitted.add(request);
          return const MultiplayerOperationResult.accepted('Turn ended.');
        },
      );
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);

      // Alice is active, so Bob sees a waiting banner and cannot end her turn.
      expect(find.byKey(const Key('game-waiting-banner')), findsOneWidget);
      expect(find.text(AppStrings.gameWaitingForTurn('Alice')), findsOneWidget);
      final waitingEnd = tester.widget<GameButton>(
        find.byKey(const Key('end-turn-button')),
      );
      expect(waitingEnd.onPressed, isNull);

      // The host broadcasts that Bob's turn is active.
      events.add(
        GameUpdatedEvent(controller.state.copyWith(activePlayerIndex: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('game-waiting-banner')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Bob',
      );
      final activeEnd = tester.widget<GameButton>(
        find.byKey(const Key('end-turn-button')),
      );
      expect(activeEnd.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('end-turn-button')));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(1));
      expect(submitted.single.kind, GameCommandKind.endTurn);
      expect(find.text('Turn ended.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('session ended dialog returns the player to the menu route', (
    tester,
  ) async {
    final events = StreamController<MultiplayerEvent>.broadcast(sync: true);
    addTearDown(events.close);
    final controller = GameController.networked(
      initialState: _state(),
      localPlayerId: 'alice',
      events: events.stream,
      submitCommand: (_) async => const MultiplayerOperationResult.accepted(),
    );
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);
    expect(find.byKey(const Key('game-waiting-banner')), findsNothing);

    events.add(
      const SessionEndedEvent(
        message: 'The host closed the session.',
        byHost: true,
        connectionLost: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('game-session-ended-dialog')), findsOneWidget);
    expect(find.text('The host closed the session.'), findsOneWidget);
    expect(find.text(AppStrings.gameSessionEndedTitle), findsOneWidget);

    await tester.tap(find.byKey(const Key('game-session-ended-return')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('game-session-ended-dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
