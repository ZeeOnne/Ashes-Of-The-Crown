import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/game/application/game_controller.dart';
import 'package:ashes_of_the_crown/features/game/presentation/political_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

GameState _freshState() => GameInitializer.initialize(
  GameConfiguration(
    seed: 2026,
    difficulty: GameDifficulty.medium,
    players: const [
      PlayerProfile(
        id: 'p0',
        displayName: 'Player 0',
        factionId: FactionId.houseValtherion,
      ),
      PlayerProfile(
        id: 'p1',
        displayName: 'Player 1',
        factionId: FactionId.houseDravenhold,
      ),
      PlayerProfile(
        id: 'p2',
        displayName: 'Player 2',
        factionId: FactionId.houseElarion,
      ),
    ],
  ),
);

/// A fresh state where the controlled player has enough legitimacy and
/// influence to establish a claim, without duplicating any game rule.
GameState _highLegitimacyState() {
  final state = _freshState();
  final profile = state.politicalState
      .profileOf('p0')!
      .copyWith(legitimacy: Legitimacy(30));
  return state.copyWith(
    politicalState: state.politicalState.copyWith(
      profiles: {...state.politicalState.profiles, 'p0': profile},
    ),
  );
}

void main() {
  group('PoliticalPage', () {
    testWidgets('renders the political screen panels', (tester) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.politicsTitle), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(
        find.text(AppStrings.politicsOverview.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.politicsCouncil.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.politicsClaims.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.politicsProposals.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.politicsRestoration.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.politicsPoliticalHistory.toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('displays legitimacy and influence', (tester) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('politics-legitimacy-card')), findsOneWidget);
      expect(find.text('20 / 100'), findsOneWidget);
      expect(find.byKey(const Key('politics-influence-card')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('politics-influence-card')),
          matching: find.text('20'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders the five council estates', (tester) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      for (final estate in EstateId.valuesInOrder) {
        expect(
          find.byKey(Key('politics-estate-${estate.name}')),
          findsOneWidget,
        );
      }
    });

    testWidgets('shows no active crown claims initially', (tester) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.politicsNoClaims), findsWidgets);
      expect(find.text(AppStrings.politicsNoClaimant), findsOneWidget);
    });

    testWidgets('shows no political proposals and a new-proposal action', (
      tester,
    ) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.politicsNoProposals), findsOneWidget);
      expect(
        find.byKey(const Key('politics-new-proposal-button')),
        findsOneWidget,
      );
    });

    testWidgets('shows restoration not yet begun', (tester) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.politicsRestorationNotBegun), findsOneWidget);
    });

    testWidgets('disables claim establishment when legitimacy is below 25', (
      tester,
    ) async {
      final controller = GameController(_freshState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('politics-establish-claim-button'));
      expect(row, findsOneWidget);
      final button = find.descendant(
        of: row,
        matching: find.byType(GameButton),
      );
      expect(tester.widget<GameButton>(button.first).onPressed, isNull);
    });

    testWidgets('establishing a claim through the controller shows the claim', (
      tester,
    ) async {
      final controller = GameController(_highLegitimacyState());
      await tester.pumpWidget(
        MaterialApp(home: PoliticalPage(controller: controller)),
      );
      await tester.pumpAndSettle();

      final establishRow = find.byKey(
        const Key('politics-establish-claim-button'),
      );
      expect(establishRow, findsOneWidget);
      final establish = find
          .descendant(of: establishRow, matching: find.byType(GameButton))
          .first;
      expect(tester.widget<GameButton>(establish).onPressed, isNotNull);

      await tester.tap(establish);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('politics-claim-composer-dialog')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('politics-claim-type-dropdown')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(AppStrings.politicsClaimTypeDynastic));
      await tester.pumpAndSettle();

      final dialog = find.byKey(const Key('politics-claim-composer-dialog'));
      final dialogButtons = find.descendant(
        of: dialog,
        matching: find.byType(GameButton),
      );
      await tester.tap(dialogButtons.last);
      await tester.pumpAndSettle();

      final establishedRow = find.byKey(
        const Key('politics-establish-claim-button'),
      );
      final establishedButton = find
          .descendant(of: establishedRow, matching: find.byType(GameButton))
          .first;
      expect(tester.widget<GameButton>(establishedButton).onPressed, isNull);
      expect(find.text(AppStrings.politicsNoClaimant), findsNothing);
    });
  });
}
