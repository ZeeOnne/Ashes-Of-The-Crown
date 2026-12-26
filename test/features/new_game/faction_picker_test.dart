import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/new_game/application/new_game_controller.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/widgets/faction_picker.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FactionPicker', () {
    Future<void> pumpFixture(
      WidgetTester tester, {
      required NewGameController controller,
      int playerIndex = 0,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: Scaffold(
            body: FactionPicker(
              key: const Key('setup-player-faction-0'),
              value: controller.players[playerIndex].factionId,
              isTakenByOther: (candidate) =>
                  controller.isFactionTakenByOther(playerIndex, candidate),
              holderDisplayName: (candidate) {
                final holder = controller.holderOfFaction(
                  candidate,
                  exceptIndex: playerIndex,
                );
                return holder != null
                    ? controller.players[holder].displayName
                    : null;
              },
              onChanged: (selected) =>
                  controller.setFaction(playerIndex, selected),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openPicker(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(const Key('setup-player-faction-0')),
      );
      await tester.tap(find.byKey(const Key('setup-player-faction-0')));
      await tester.pumpAndSettle();
    }

    testWidgets('displays all eight factions as cards', (tester) async {
      final controller = NewGameController();
      await pumpFixture(tester, controller: controller);
      await openPicker(tester);

      for (final faction in FactionCatalog.all) {
        final card = find.byKey(Key('faction-card-${faction.id.name}'));
        expect(card, findsOneWidget, reason: faction.name);
        expect(
          find.descendant(of: card, matching: find.text(faction.name)),
          findsOneWidget,
          reason: faction.name,
        );
      }

      await tester.tap(find.byKey(const Key('setup-player-faction-0')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('exposes every faction description and attribute', (
      tester,
    ) async {
      final controller = NewGameController();
      await pumpFixture(tester, controller: controller);
      await openPicker(tester);

      final valtherion = FactionCatalog.byId(FactionId.houseValtherion);
      final valtherionCard = find.byKey(Key('faction-card-houseValtherion'));
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.textContaining('banking heart of the old empire'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(valtherion.doctrine.name),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.textContaining(valtherion.doctrine.description),
        ),
        findsOneWidget,
      );
      for (final strength in valtherion.strengths) {
        expect(
          find.descendant(of: valtherionCard, matching: find.text(strength)),
          findsOneWidget,
          reason: strength,
        );
      }
      for (final weakness in valtherion.weaknesses) {
        expect(
          find.descendant(of: valtherionCard, matching: find.text(weakness)),
          findsOneWidget,
          reason: weakness,
        );
      }
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(AppStrings.setupFactionBalance.toUpperCase()),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(AppStrings.setupFactionDoctrine.toUpperCase()),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(AppStrings.setupFactionStrengths.toUpperCase()),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(AppStrings.setupFactionWeaknesses.toUpperCase()),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: valtherionCard,
          matching: find.text(valtherion.domain.displayName),
        ),
        findsOneWidget,
      );

      // Balance ratings stay descriptive: every rating within 1-5.
      for (final faction in FactionCatalog.all) {
        expect(faction.balance.economy, inInclusiveRange(1, 5));
        expect(faction.balance.military, inInclusiveRange(1, 5));
        expect(faction.balance.diplomacy, inInclusiveRange(1, 5));
        expect(faction.balance.intrigue, inInclusiveRange(1, 5));
        expect(faction.balance.research, inInclusiveRange(1, 5));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('selecting a faction updates the controller', (tester) async {
      final controller = NewGameController();
      await pumpFixture(tester, controller: controller, playerIndex: 0);

      expect(controller.players[0].factionId, FactionId.houseValtherion);

      await openPicker(tester);
      await tester.tap(find.text('House Elarion'));
      await tester.pumpAndSettle();

      expect(controller.players[0].factionId, FactionId.houseElarion);
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing a selection updates the controller', (tester) async {
      final controller = NewGameController();
      await pumpFixture(tester, controller: controller, playerIndex: 0);

      await openPicker(tester);
      await tester.tap(find.text('House Elarion'));
      await tester.pumpAndSettle();
      expect(controller.players[0].factionId, FactionId.houseElarion);

      await openPicker(tester);
      await tester.tap(find.text('House Thornwyck'));
      await tester.pumpAndSettle();
      expect(controller.players[0].factionId, FactionId.houseThornwyck);
      expect(tester.takeException(), isNull);
    });

    testWidgets('prevents duplicate faction selections', (tester) async {
      final controller = NewGameController();
      addTearDown(controller.dispose);
      await pumpFixture(tester, controller: controller, playerIndex: 1);

      // Player 1 defaults to Dravenhold; Valtherion is held by player 0.
      expect(controller.players[1].factionId, FactionId.houseDravenhold);

      await openPicker(tester);
      expect(
        find.text(AppStrings.setupFactionTakenBy('Player 1')),
        findsOneWidget,
      );

      await tester.tap(find.text('House Valtherion'));
      await tester.pumpAndSettle();

      expect(controller.players[1].factionId, FactionId.houseDravenhold);
      expect(controller.hasDuplicateFactions, isFalse);
      expect(tester.takeException(), isNull);
    });

    test('controller rejects duplicate factions directly', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(
        controller.setFaction(1, controller.players[0].factionId),
        isFalse,
      );
      expect(controller.players[1].factionId, FactionId.values[1]);
      expect(controller.hasDuplicateFactions, isFalse);
    });

    test('preserves the 2 to 8 player setup with unique factions', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(controller.playerCount, 2);
      expect(controller.setPlayerCount(1), isFalse);
      expect(controller.setPlayerCount(9), isFalse);
      expect(controller.playerCount, 2);

      for (var count = 3; count <= 8; count++) {
        expect(controller.setPlayerCount(count), isTrue);
        expect(controller.playerCount, count);
      }

      final factions = controller.players
          .map((player) => player.factionId)
          .toList();
      expect(factions.toSet(), hasLength(8));
      expect(factions, FactionId.values);
      expect(controller.canIncreasePlayers, isFalse);
      expect(controller.isValid, isTrue);

      expect(controller.setPlayerCount(4), isTrue);
      expect(controller.playerCount, 4);
      expect(controller.setPlayerCount(2), isTrue);
      expect(controller.playerCount, 2);
    });
  });
}
