import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/dialogs/action_confirm_dialog.dart';
import 'package:ashes_of_the_crown/features/game/presentation/dialogs/building_detail_dialog.dart';
import 'package:ashes_of_the_crown/features/game/presentation/construction_ledger_page.dart';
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

Future<void> pumpLedger(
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
      home: ConstructionLedgerPage(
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

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

bool _buttonEnabled(WidgetTester tester, String key) =>
    tester.widget<GameButton>(find.byKey(Key(key))).onPressed != null;

void main() {
  testWidgets(
    'lists every building type with its cost, effects, and live status',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpLedger(tester, controller);

      for (final type in BuildingType.values) {
        expect(find.byKey(Key('ledger-${type.name}')), findsOneWidget);
      }

      expect(find.byKey(const Key('ledger-lumberCamp')), findsOneWidget);
      expect(_text(tester, 'ledger-status-lumberCamp'), 'Ready to construct');
      expect(find.text('Cost: 20 Crown, 5 Stone'), findsOneWidget);
      expect(find.text('+5 Timber  ·  Upkeep 2 Crown'), findsOneWidget);
      expect(_buttonEnabled(tester, 'ledger-action-lumberCamp'), isTrue);

      expect(find.byKey(const Key('ledger-farm')), findsOneWidget);
      expect(
        _text(tester, 'ledger-status-farm'),
        'Requires settlement development level 3 (current 2)',
      );
      expect(_buttonEnabled(tester, 'ledger-action-farm'), isFalse);

      expect(find.byKey(const Key('ledger-port')), findsOneWidget);
      expect(_buttonEnabled(tester, 'ledger-action-port'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reviewing a building opens its details without committing', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller);

    await _tapVisible(
      tester,
      find.byKey(const Key('ledger-review-lumberCamp')),
    );
    expect(find.byType(BuildingDetailDialog), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('building-detail-close')));

    expect(find.byType(ConstructionLedgerPage), findsOneWidget);
    expect(_text(tester, 'treasury-value'), '100');
    expect(controller.lastResult, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'constructing from the ledger deducts cost and refreshes the UI',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await pumpLedger(tester, controller);

      await _tapVisible(
        tester,
        find.byKey(const Key('ledger-action-lumberCamp')),
      );
      expect(find.byType(ActionConfirmDialog), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));

      expect(find.byType(ConstructionLedgerPage), findsOneWidget);
      expect(find.textContaining('Lumber Camp constructed'), findsOneWidget);
      expect(_text(tester, 'treasury-value'), '80');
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

  testWidgets('upgrading from the ledger increases the level and effects', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller);

    await _tapVisible(
      tester,
      find.byKey(const Key('ledger-action-lumberCamp')),
    );
    await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('ledger-action-farm')));
    expect(find.byType(ActionConfirmDialog), findsOneWidget);
    expect(find.textContaining('Upgrade Farm to Level 2?'), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('confirm-action-button')));

    expect(find.textContaining('Farm upgraded to level 2'), findsOneWidget);
    expect(
      _text(tester, 'ledger-status-farm'),
      'Requires settlement development level 6 (current 4)',
    );
    expect(_text(tester, 'treasury-value'), '50');
    expect(
      controller.state
          .settlementById('alice-seat')
          ?.buildingOf(BuildingType.farm)!
          .level,
      2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled confirmation leaves state unchanged', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller);

    await _tapVisible(
      tester,
      find.byKey(const Key('ledger-review-lumberCamp')),
    );
    expect(find.byType(BuildingDetailDialog), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('building-detail-action')));
    expect(find.byType(ActionConfirmDialog), findsOneWidget);
    await _tapVisible(tester, find.byKey(const Key('confirm-action-cancel')));

    expect(find.byType(ConstructionLedgerPage), findsOneWidget);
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

  testWidgets('insufficient resources disable construction from the ledger', (
    tester,
  ) async {
    final controller = _controller(aliceBroke: true);
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller);

    expect(find.textContaining('short 20 Crown, 5 Stone'), findsOneWidget);
    expect(_buttonEnabled(tester, 'ledger-action-lumberCamp'), isFalse);

    await _tapVisible(
      tester,
      find.byKey(const Key('ledger-action-lumberCamp')),
    );
    expect(find.byType(ActionConfirmDialog), findsNothing);
    expect(_text(tester, 'treasury-value'), '0');
    expect(controller.lastResult, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a settlement not owned by the active player blocks ledger actions',
    (tester) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      final bobSeat = controller.state.domainOf('bob').settlements.single;
      await pumpLedger(tester, controller, settlementId: bobSeat.id);

      expect(find.byKey(const Key('ledger-not-owned-notice')), findsOneWidget);
      expect(
        _text(tester, 'ledger-status-lumberCamp'),
        'Not owned by your domain',
      );
      expect(_buttonEnabled(tester, 'ledger-action-lumberCamp'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders on a narrow window without overflowing', (tester) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller, size: const Size(800, 900));

    expect(find.byKey(const Key('ledger-lumberCamp')), findsOneWidget);
    expect(find.byKey(const Key('ledger-farm')), findsOneWidget);
    expect(find.byKey(const Key('ledger-action-lumberCamp')), findsOneWidget);
    expect(find.byKey(const Key('ledger-review-lumberCamp')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('activates the back button from the keyboard and returns', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await pumpLedger(tester, controller);
    expect(find.byType(ConstructionLedgerPage), findsOneWidget);

    final back = tester.widget<GameButton>(
      find.byKey(const Key('management-back')),
    );
    expect(back.autofocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(ConstructionLedgerPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
