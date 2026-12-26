import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

GameState _state({bool aliceBroke = false}) {
  final state = GameInitializer.initialize(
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
  if (!aliceBroke) return state;
  return state.copyWith(
    players: [
      state.playerById('alice')!.copyWith(resources: ResourceInventory.zero()),
      state.playerById('bob')!,
    ],
  );
}

GameController _controller({bool aliceBroke = false}) =>
    GameController(_state(aliceBroke: aliceBroke));

GameState _eightPlayerState() {
  return GameInitializer.initialize(
    GameConfiguration(
      seed: 2026,
      difficulty: GameDifficulty.medium,
      players: [
        for (var i = 0; i < 8; i++)
          PlayerProfile(
            id: 'p$i',
            displayName: 'Player ${i + 1}',
            factionId: FactionId.values[i],
          ),
      ],
    ),
  );
}

Future<void> _pumpGame(
  WidgetTester tester,
  GameController controller, {
  Size size = const Size(1400, 950),
}) async {
  await tester.binding.setSurfaceSize(size);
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

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets(
    'dashboard shows the active ruler, resources, domain, and economy',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);

      final alice = controller.activeDomain;
      final settlement = alice.settlements.single;

      expect(_text(tester, 'active-player-name'), 'Alice');
      expect(
        _text(tester, 'active-player-faction'),
        contains('House Valtherion'),
      );
      expect(_text(tester, 'round-label'), 'Round 1');
      expect(_text(tester, 'turn-position'), 'Turn 1 of 2');

      expect(_text(tester, 'treasury-value'), '100');
      expect(_text(tester, 'resource-value-grain'), '50');
      expect(_text(tester, 'resource-value-timber'), '40');
      expect(_text(tester, 'resource-value-iron'), '30');
      expect(_text(tester, 'resource-value-stone'), '30');
      expect(_text(tester, 'resource-value-luxuryGoods'), '10');
      expect(_text(tester, 'resource-value-influence'), '20');

      expect(find.byKey(const Key('settlement-name')), findsOneWidget);
      expect(_text(tester, 'settlement-name'), settlement.name);
      expect(find.byKey(const Key('standing-farm')), findsOneWidget);
      expect(find.byKey(const Key('construct-lumberCamp')), findsOneWidget);
      expect(find.byKey(const Key('stat-regions')), findsOneWidget);
      expect(find.byKey(const Key('stat-total-value')), findsOneWidget);

      expect(_text(tester, 'production-summary'), '+6 Grain');
      expect(_text(tester, 'upkeep-summary'), '2 Crown');
      expect(_text(tester, 'income-summary'), AppStrings.gameNoIncome);
      expect(_text(tester, 'net-summary'), '−2 Crown, +6 Grain');
      expect(_text(tester, 'projected-treasury'), '+98 CR');
      expect(find.byKey(const Key('upkeep-ok')), findsOneWidget);
      expect(find.byKey(const Key('upkeep-warning')), findsNothing);

      // Bob appears in the turn order panel.
      expect(find.text('Bob'), findsWidgets);
      expect(find.text(AppStrings.gameActiveLabel), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('blocked actions show engine reasons and are disabled', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    final upgradeFarm = tester.widget<GameButton>(
      find.byKey(const Key('upgrade-farm')),
    );
    expect(upgradeFarm.onPressed, isNull);
    expect(
      _text(tester, 'blocked-upgrade-farm'),
      'Requires settlement development level 3 (current 2)',
    );

    final constructPort = tester.widget<GameButton>(
      find.byKey(const Key('construct-port')),
    );
    expect(constructPort.onPressed, isNull);
    expect(find.byKey(const Key('blocked-construct-port')), findsOneWidget);

    // Lumber Camp has no requirements and is affordable at the start.
    final constructLumber = tester.widget<GameButton>(
      find.byKey(const Key('construct-lumberCamp')),
    );
    expect(constructLumber.onPressed, isNotNull);
    expect(find.byKey(const Key('blocked-construct-lumberCamp')), findsNothing);
  });

  testWidgets('inspecting a building opens the ledger with levels and status', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    await _tapVisible(tester, find.byKey(const Key('inspect-farm')));

    expect(find.byKey(const Key('building-detail-standing')), findsOneWidget);
    expect(find.byKey(const Key('detail-level-1')), findsOneWidget);
    expect(find.byKey(const Key('detail-level-2')), findsOneWidget);
    expect(find.byKey(const Key('detail-level-3')), findsOneWidget);
    expect(find.byKey(const Key('building-detail-affordable')), findsOneWidget);
    expect(find.byKey(const Key('building-detail-blocked')), findsOneWidget);
    expect(
      find.text('Requires settlement development level 3 (current 2)'),
      findsWidgets,
    );
    // Requirements are shown as an unmet checklist item.
    expect(find.text(AppStrings.dialogRequirementMissing), findsWidgets);

    // The blocked upgrade is not offered from the ledger, and closing leaves
    // the game state untouched.
    expect(find.byKey(const Key('building-detail-action')), findsNothing);
    final before = controller.state;
    await _tapVisible(tester, find.byKey(const Key('building-detail-close')));
    expect(identical(controller.state, before), isTrue);
    expect(find.byKey(const Key('building-detail-standing')), findsNothing);
  });

  testWidgets(
    'constructing a building from the ledger goes through confirmation',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);
      final settlementId = controller.activeDomain.settlements.single.id;

      await _tapVisible(tester, find.byKey(const Key('inspect-lumberCamp')));
      expect(find.byKey(const Key('building-detail-action')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('building-detail-action')),
          matching: find.text(AppStrings.dialogProceedConstruct),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cost-crown')), findsOneWidget);
      expect(find.byKey(const Key('cost-stone')), findsOneWidget);
      expect(find.byKey(const Key('building-detail-action')), findsOneWidget);

      await _tapVisible(
        tester,
        find.byKey(const Key('building-detail-action')),
      );
      expect(find.text('Construct Lumber Camp?'), findsOneWidget);
      expect(find.byKey(const Key('confirm-affordable')), findsOneWidget);
      expect(find.byKey(const Key('confirm-holdings-after')), findsOneWidget);

      // Confirmation has not changed the game yet.
      expect(
        controller.state
            .settlementById(settlementId)!
            .hasBuilding(BuildingType.lumberCamp),
        isFalse,
      );

      await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));
      expect(
        controller.state
            .settlementById(settlementId)!
            .hasBuilding(BuildingType.lumberCamp),
        isTrue,
      );
      expect(_text(tester, 'treasury-value'), '80');
      expect(find.byKey(const Key('standing-lumberCamp')), findsOneWidget);
      expect(find.byKey(const Key('construct-lumberCamp')), findsNothing);
      expect(
        _text(tester, 'game-notice-text'),
        contains('Lumber Camp constructed'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelling confirmation leaves state and dashboard unchanged', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);
    final before = controller.state;

    await _tapVisible(tester, find.byKey(const Key('construct-lumberCamp')));
    expect(find.text('Construct Lumber Camp?'), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('confirm-action-cancel')));

    expect(find.text('Construct Lumber Camp?'), findsNothing);
    expect(identical(controller.state, before), isTrue);
    expect(_text(tester, 'treasury-value'), '100');
    expect(find.byKey(const Key('standing-farm')), findsOneWidget);
    expect(find.byKey(const Key('standing-lumberCamp')), findsNothing);
  });

  testWidgets('upgrading a building updates levels, production, and upkeep', (
    tester,
  ) async {
    final controller = _controller();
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
    await _pumpGame(tester, controller);

    expect(find.byKey(const Key('blocked-upgrade-farm')), findsNothing);
    expect(_text(tester, 'level-farm'), 'Level 1 of 3');
    expect(_text(tester, 'production-summary'), '+6 Grain, +5 Timber');
    expect(_text(tester, 'upkeep-summary'), '4 Crown');

    await _tapVisible(tester, find.byKey(const Key('upgrade-farm')));
    expect(find.text('Upgrade Farm to Level 2?'), findsOneWidget);
    expect(find.byKey(const Key('confirm-blocked')), findsNothing);
    await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));

    expect(_text(tester, 'level-farm'), 'Level 2 of 3');
    expect(_text(tester, 'treasury-value'), '50');
    expect(_text(tester, 'production-summary'), '+10 Grain, +5 Timber');
    expect(_text(tester, 'upkeep-summary'), '5 Crown');
    expect(find.byKey(const Key('upkeep-ok')), findsOneWidget);
    expect(_text(tester, 'game-notice-text'), contains('level 2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ending turns advances players and shows the economic report', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    await _tapVisible(tester, find.byKey(const Key('end-turn-button')));
    expect(_text(tester, 'active-player-name'), 'Bob');
    expect(_text(tester, 'turn-position'), 'Turn 2 of 2');
    expect(_text(tester, 'round-label'), 'Round 1');
    expect(_text(tester, 'game-notice-text'), contains('Bob'));
    expect(_text(tester, 'game-notice-text'), contains('active'));
    expect(find.text(AppStrings.gameEndTurnResolve), findsOneWidget);
    expect(controller.state.round, 1);

    await _tapVisible(tester, find.byKey(const Key('end-turn-button')));
    expect(find.text('Round 1 Complete'), findsOneWidget);
    expect(find.textContaining('Round 2 begins with Alice'), findsOneWidget);
    expect(find.byKey(const Key('economic-report-continue')), findsOneWidget);
    expect(_text(tester, 'report-treasury-alice'), '100 → 98 CR');
    expect(_text(tester, 'report-treasury-bob'), '100 → 98 CR');
    expect(_text(tester, 'report-net-alice'), '−2 Crown, +6 Grain');
    expect(
      _text(tester, 'report-resources-alice'),
      contains('98 Crown, 56 Grain'),
    );
    expect(find.byKey(const Key('report-crisis-alice')), findsNothing);
    expect(find.text(AppStrings.economicReportSolventNote), findsNWidgets(2));

    await _tapVisible(
      tester,
      find.byKey(const Key('economic-report-continue')),
    );
    expect(find.text('Round 1 Complete'), findsNothing);
    expect(_text(tester, 'round-label'), 'Round 2');
    expect(_text(tester, 'active-player-name'), 'Alice');
    expect(_text(tester, 'turn-position'), 'Turn 1 of 2');
    expect(_text(tester, 'treasury-value'), '98');
    expect(_text(tester, 'resource-value-grain'), '56');
    expect(_text(tester, 'game-notice-text'), AppStrings.gameResolvedRound(1));
    expect(controller.state.round, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'maintenance crisis is warned about and explained in the report',
    (tester) async {
      final controller = _controller(aliceBroke: true);
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);

      expect(find.byKey(const Key('upkeep-warning')), findsOneWidget);
      expect(find.byKey(const Key('upkeep-ok')), findsNothing);
      expect(
        _text(tester, 'upkeep-warning-detail'),
        contains('missing 2 Crown'),
      );
      expect(_text(tester, 'projected-treasury'), '−2 CR');

      await _tapVisible(tester, find.byKey(const Key('end-turn-button')));
      await _tapVisible(tester, find.byKey(const Key('end-turn-button')));

      expect(find.text('Round 1 Complete'), findsOneWidget);
      expect(find.byKey(const Key('report-crisis-alice')), findsOneWidget);
      expect(find.textContaining('sold for 20 Crown'), findsOneWidget);
      expect(find.byKey(const Key('report-crisis-bob')), findsNothing);

      await _tapVisible(
        tester,
        find.byKey(const Key('economic-report-continue')),
      );
      expect(_text(tester, 'active-player-name'), 'Alice');
      expect(_text(tester, 'round-label'), 'Round 2');
      expect(_text(tester, 'treasury-value'), '20');
      expect(find.byKey(const Key('standing-farm')), findsNothing);
      expect(find.text(AppStrings.gameNoBuildingsHere), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dashboard supports eight players and shows the full turn order',
    (tester) async {
      final controller = GameController(_eightPlayerState());
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);

      expect(_text(tester, 'active-player-name'), 'Player 1');
      expect(_text(tester, 'turn-position'), 'Turn 1 of 8');
      expect(_text(tester, 'round-label'), 'Round 1');
      for (var i = 0; i < 8; i++) {
        expect(find.text('Player ${i + 1}'), findsWidgets);
      }
      expect(tester.takeException(), isNull);

      await _tapVisible(tester, find.byKey(const Key('end-turn-button')));
      expect(_text(tester, 'active-player-name'), 'Player 2');
      expect(_text(tester, 'turn-position'), 'Turn 2 of 8');
      expect(_text(tester, 'round-label'), 'Round 1');
      expect(_text(tester, 'game-notice-text'), contains('Player 2'));
      expect(controller.state.activePlayer.id, 'p1');
      expect(controller.state.round, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leave asks for confirmation before abandoning the campaign', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(1400, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open-game'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GamePage(controller: controller),
                  ),
                ),
                child: const Text('Open game'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-game')));
    await tester.pumpAndSettle();
    expect(find.byType(GamePage), findsOneWidget);

    // Stay keeps the campaign open.
    await _tapVisible(tester, find.byKey(const Key('leave-game-button')));
    expect(find.text(AppStrings.gameLeaveTitle), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('leave-stay-button')));
    expect(find.text(AppStrings.gameLeaveTitle), findsNothing);
    expect(find.byType(GamePage), findsOneWidget);

    // Confirming returns to the previous screen.
    await _tapVisible(tester, find.byKey(const Key('leave-game-button')));
    await _tapVisible(tester, find.byKey(const Key('leave-confirm-button')));
    expect(find.byType(GamePage), findsNothing);
    expect(find.byKey(const Key('open-game')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow windows use a single column without overflowing', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller, size: const Size(800, 900));

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('upkeep-ok')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('stat-regions')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
