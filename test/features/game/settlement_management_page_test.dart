import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/dialogs/action_confirm_dialog.dart';
import 'package:ashes_of_the_crown/features/game/presentation/dialogs/building_detail_dialog.dart';
import 'package:ashes_of_the_crown/features/game/presentation/construction_ledger_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/settlement_management_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

Future<void> pumpManagement(
  WidgetTester tester,
  GameController controller, {
  String? settlementId,
  Size size = const Size(1400, 950),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: SettlementManagementPage(
        controller: controller,
        settlementId:
            settlementId ?? controller.activeDomain.settlements.single.id,
      ),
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

String _text(WidgetTester tester, String key) {
  final keyed = find.byKey(Key(key));
  final first = keyed.evaluate().first;
  if (first.widget is Text) {
    return tester.widget<Text>(keyed).data!;
  }
  final texts = tester.widgetList<Text>(
    find.descendant(of: keyed, matching: find.byType(Text)),
  );
  return texts.last.data!;
}

bool _buttonEnabled(WidgetTester tester, String key) =>
    tester.widget<GameButton>(find.byKey(Key(key))).onPressed != null;

void main() {
  testWidgets(
    'shows the settlement name, region, development level, and economic value',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      final settlement = controller.activeDomain.settlements.single;
      final region = controller.state.world.regionById(settlement.regionId);

      expect(_text(tester, 'manage-settlement-name'), settlement.name);
      expect(_text(tester, 'manage-settlement-region'), contains(region.name));
      expect(
        _text(tester, 'manage-settlement-region'),
        contains(region.terrain.displayName),
      );
      expect(_text(tester, 'manage-settlement-development-level'), '2');
      expect(_text(tester, 'manage-settlement-buildings-value'), '1');
      expect(_text(tester, 'manage-settlement-asset-value'), '40 CR');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'lists the standing farm with its level, production, and upkeep',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      expect(find.byKey(const Key('manage-standing-farm')), findsOneWidget);
      expect(_text(tester, 'level-farm'), 'Level 1 of 3');
      expect(find.textContaining('+6 Grain'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lists available construction with costs and effects', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpManagement(tester, controller);

    expect(
      find.byKey(const Key('manage-available-lumberCamp')),
      findsOneWidget,
    );
    expect(find.text('Cost: 20 Crown, 5 Stone'), findsOneWidget);
    expect(find.text('+5 Timber  ·  Upkeep 2 Crown'), findsOneWidget);
    expect(_buttonEnabled(tester, 'construct-lumberCamp'), isTrue);
    expect(find.byKey(const Key('manage-available-market')), findsOneWidget);
    expect(find.text('Cost: 30 Crown, 20 Timber, 10 Stone'), findsOneWidget);
    expect(find.textContaining('+8 Crown income'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opens the construction ledger from the management page and returns',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      await _tapVisible(tester, find.byKey(const Key('manage-open-ledger')));
      expect(find.byType(ConstructionLedgerPage), findsOneWidget);
      expect(find.byKey(const Key('ledger-lumberCamp')), findsOneWidget);
      expect(find.byKey(const Key('ledger-farm')), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('management-back')));
      expect(find.byType(ConstructionLedgerPage), findsNothing);
      expect(find.byKey(const Key('manage-settlement-name')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('navigates from the dashboard to the management page and back', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    final settlement = controller.activeDomain.settlements.single;
    await _tapVisible(
      tester,
      find.byKey(Key('manage-settlement-${settlement.id}')),
    );
    expect(find.byType(SettlementManagementPage), findsOneWidget);
    expect(_text(tester, 'manage-settlement-name'), settlement.name);

    await _tapVisible(tester, find.byKey(const Key('management-back')));
    expect(find.byType(SettlementManagementPage), findsNothing);
    expect(find.byKey(const Key('active-player-name')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ending a turn returns to the dashboard for the next ruler', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    final settlement = controller.activeDomain.settlements.single;
    await _tapVisible(
      tester,
      find.byKey(Key('manage-settlement-${settlement.id}')),
    );
    expect(find.byType(SettlementManagementPage), findsOneWidget);

    await _tapVisible(tester, find.byKey(const Key('end-turn-button')));

    expect(find.byType(SettlementManagementPage), findsNothing);
    expect(find.byType(GamePage), findsOneWidget);
    expect(_text(tester, 'active-player-name'), 'Bob');
    expect(_text(tester, 'turn-position'), 'Turn 2 of 2');
    expect(_text(tester, 'round-label'), 'Round 1');
    expect(controller.state.activePlayer.id, 'bob');
    expect(controller.state.round, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ending the final turn from management shows the report and returns to '
      'the first ruler', (tester) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpGame(tester, controller);

    await _tapVisible(
      tester,
      find.byKey(
        Key(
          'manage-settlement-${controller.activeDomain.settlements.single.id}',
        ),
      ),
    );
    await _tapVisible(tester, find.byKey(const Key('end-turn-button')));
    expect(find.byType(GamePage), findsOneWidget);
    expect(_text(tester, 'active-player-name'), 'Bob');

    final bobSeat = controller.state.settlementsOwnedBy('bob').single.id;
    await _tapVisible(tester, find.byKey(Key('manage-settlement-$bobSeat')));
    await _tapVisible(tester, find.byKey(const Key('end-turn-button')));

    expect(find.text('Round 1 Complete'), findsOneWidget);
    expect(find.byKey(const Key('economic-report-continue')), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const Key('economic-report-continue')),
    );

    expect(find.byType(SettlementManagementPage), findsNothing);
    expect(find.byType(GamePage), findsOneWidget);
    expect(_text(tester, 'active-player-name'), 'Alice');
    expect(_text(tester, 'turn-position'), 'Turn 1 of 2');
    expect(_text(tester, 'round-label'), 'Round 2');
    expect(controller.state.round, 2);
    expect(controller.state.activePlayer.id, 'alice');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'constructing a building deducts cost, adds the building, and refreshes',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      await _tapVisible(tester, find.byKey(const Key('construct-lumberCamp')));
      expect(find.byType(ActionConfirmDialog), findsOneWidget);
      expect(find.byKey(const Key('confirm-action-button')), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));

      expect(find.byType(SettlementManagementPage), findsOneWidget);
      expect(find.textContaining('Lumber Camp constructed'), findsOneWidget);
      expect(_text(tester, 'treasury-value'), '80');
      expect(
        find.byKey(const Key('manage-standing-lumberCamp')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('manage-available-lumberCamp')),
        findsNothing,
      );
      expect(
        controller.state
            .settlementById('alice-seat')
            ?.buildingOf(BuildingType.lumberCamp)
            ?.level,
        1,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'upgrading a building increases its level, production, and upkeep',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      await _tapVisible(tester, find.byKey(const Key('construct-lumberCamp')));
      await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('upgrade-farm')));
      expect(find.byType(ActionConfirmDialog), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));

      expect(find.textContaining('Farm upgraded to level 2'), findsOneWidget);
      expect(_text(tester, 'level-farm'), 'Level 2 of 3');
      expect(find.text('+10 Grain  ·  Upkeep 3 Crown'), findsOneWidget);
      expect(_text(tester, 'treasury-value'), '50');
      expect(
        controller.state
            .settlementById('alice-seat')
            ?.buildingOf(BuildingType.farm)!
            .level,
        2,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a cancelled confirmation leaves state unchanged', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpManagement(tester, controller);

    await _tapVisible(tester, find.byKey(const Key('inspect-lumberCamp')));
    expect(find.byType(BuildingDetailDialog), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('building-detail-action')));
    expect(find.byType(ActionConfirmDialog), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('confirm-action-cancel')));

    expect(find.byType(SettlementManagementPage), findsOneWidget);
    expect(_text(tester, 'treasury-value'), '100');
    expect(controller.lastResult, isNull);
    expect(
      controller.state
          .settlementById('alice-seat')
          ?.buildingOf(BuildingType.lumberCamp),
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'insufficient resources block construction and show the shortfall',
    (tester) async {
      final controller = _controller(aliceBroke: true);
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);

      expect(_buttonEnabled(tester, 'construct-lumberCamp'), isFalse);
      expect(find.textContaining('short 20 Crown, 5 Stone'), findsOneWidget);
      expect(find.byType(ActionConfirmDialog), findsNothing);

      expect(_text(tester, 'treasury-value'), '0');
      expect(controller.lastResult, isNull);
      expect(
        controller.state
            .settlementById('alice-seat')
            ?.buildingOf(BuildingType.lumberCamp),
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a settlement not owned by the active player blocks management actions',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      final bobSeat = controller.state.domainOf('bob').settlements.single;
      await pumpManagement(tester, controller, settlementId: bobSeat.id);

      expect(_text(tester, 'manage-settlement-name'), bobSeat.name);
      expect(find.byKey(const Key('manage-not-owned-notice')), findsOneWidget);
      expect(find.text('Unavailable'), findsAtLeastNWidgets(1));
      expect(_buttonEnabled(tester, 'upgrade-farm'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders on a narrow window without overflowing', (tester) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpManagement(tester, controller, size: const Size(800, 900));

    expect(find.byKey(const Key('manage-settlement-name')), findsOneWidget);
    expect(find.byKey(const Key('manage-standing-farm')), findsOneWidget);
    expect(
      find.byKey(const Key('manage-available-lumberCamp')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('manage-open-ledger')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'activates the back button from the keyboard and returns to the dashboard',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpGame(tester, controller);

      final settlement = controller.activeDomain.settlements.single;
      await _tapVisible(
        tester,
        find.byKey(Key('manage-settlement-${settlement.id}')),
      );
      expect(find.byType(SettlementManagementPage), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(SettlementManagementPage), findsNothing);
      expect(find.byKey(const Key('active-player-name')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'activates the construction ledger and returns from the keyboard',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpManagement(tester, controller);
      expect(find.byType(SettlementManagementPage), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('manage-open-ledger')));
      expect(find.byType(ConstructionLedgerPage), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(ConstructionLedgerPage), findsNothing);
      expect(find.byKey(const Key('manage-settlement-name')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
