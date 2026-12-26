import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/core/theme/app_theme.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/new_game/application/new_game_controller.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/new_game_page.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<NewGameController> pumpSetup(
    WidgetTester tester, {
    NewGameController? controller,
    Size size = const Size(1280, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final active = controller ?? NewGameController();
    addTearDown(active.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: NewGamePage(controller: active),
      ),
    );
    await tester.pumpAndSettle();
    return active;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  TextField textField(WidgetTester tester, Key key) =>
      tester.widget<TextField>(find.byKey(key));

  testWidgets('configure step shows difficulty, seed, and two rulers', (
    tester,
  ) async {
    final controller = await pumpSetup(tester);

    expect(find.text(AppStrings.setupConfigureTitle), findsOneWidget);
    expect(find.text('1. ${AppStrings.setupConfigureStep}'), findsOneWidget);
    expect(find.text('2. ${AppStrings.setupReviewStep}'), findsOneWidget);
    expect(find.byKey(const Key('setup-review-button')), findsOneWidget);
    expect(find.byKey(const Key('setup-back-button')), findsNothing);

    for (final difficulty in GameDifficulty.values) {
      expect(
        find.byKey(Key('setup-difficulty-${difficulty.name}')),
        findsOneWidget,
      );
    }
    expect(controller.difficulty, GameDifficulty.medium);
    expect(
      textField(tester, const Key('setup-seed-field')).controller!.text,
      '2026',
    );

    expect(find.byKey(const Key('setup-player-name-0')), findsOneWidget);
    expect(find.byKey(const Key('setup-player-name-1')), findsOneWidget);
    expect(find.byKey(const Key('setup-player-name-2')), findsNothing);
    expect(find.text('2 Players'), findsOneWidget);
    expect(find.text('Player 1'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('generate seed, difficulty, and player count update the draft', (
    tester,
  ) async {
    final controller = await pumpSetup(
      tester,
      controller: NewGameController(generateSeed: () => 987654),
    );

    await tapVisible(
      tester,
      find.byKey(const Key('setup-generate-seed-button')),
    );
    expect(controller.seedText, '987654');
    expect(
      textField(tester, const Key('setup-seed-field')).controller!.text,
      '987654',
    );

    await tapVisible(tester, find.byKey(const Key('setup-difficulty-hard')));
    expect(controller.difficulty, GameDifficulty.hard);

    await tapVisible(
      tester,
      find.byKey(const Key('setup-player-count-increase')),
    );
    await tapVisible(
      tester,
      find.byKey(const Key('setup-player-count-increase')),
    );
    expect(controller.playerCount, 4);
    expect(find.byKey(const Key('setup-player-name-3')), findsOneWidget);
    expect(find.text('4 Players'), findsOneWidget);
    expect(
      controller.players.map((player) => player.factionId).toSet(),
      hasLength(4),
    );

    await tapVisible(
      tester,
      find.byKey(const Key('setup-player-count-decrease')),
    );
    expect(controller.playerCount, 3);
    expect(find.byKey(const Key('setup-player-name-3')), findsNothing);
    expect(find.text('3 Players'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'invalid seed and blank names show inline errors and block review',
    (tester) async {
      final controller = await pumpSetup(tester);

      await tester.enterText(find.byKey(const Key('setup-seed-field')), 'abc');
      await tester.pumpAndSettle();
      expect(
        find.text(
          AppStrings.seedInvalidError(
            NewGameController.minSeed,
            NewGameController.maxSeed,
          ),
        ),
        findsWidgets,
      );

      await tester.enterText(find.byKey(const Key('setup-seed-field')), '2026');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('setup-player-name-0')), '');
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.playerNameRequiredError(1)), findsWidgets);

      await tester.tap(find.byKey(const Key('setup-review-button')));
      await tester.pumpAndSettle();
      expect(controller.isReviewing, isFalse);
      expect(find.text(AppStrings.setupReviewTitle), findsNothing);

      await tester.enterText(
        find.byKey(const Key('setup-player-name-0')),
        'Alice',
      );
      await tester.pumpAndSettle();
      expect(controller.isValid, isTrue);

      await tester.tap(find.byKey(const Key('setup-review-button')));
      await tester.pumpAndSettle();
      expect(controller.isReviewing, isTrue);
      expect(find.text(AppStrings.setupReviewTitle), findsOneWidget);
      expect(find.byKey(const Key('setup-review-summary')), findsOneWidget);
      expect(find.byKey(const Key('review-player-0')), findsOneWidget);
      expect(find.byKey(const Key('review-player-1')), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      expect(find.text(AppStrings.setupPlayerCountLabel(2)), findsWidgets);

      await tester.tap(find.byKey(const Key('setup-back-button')));
      await tester.pumpAndSettle();
      expect(controller.isReviewing, isFalse);
      expect(find.text(AppStrings.setupConfigureTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('review shows turn order and starting game opens the dashboard', (
    tester,
  ) async {
    final controller = await pumpSetup(tester);

    await tester.enterText(
      find.byKey(const Key('setup-player-name-0')),
      'Alice',
    );
    await tester.enterText(find.byKey(const Key('setup-player-name-1')), 'Bob');
    await tester.pumpAndSettle();

    final bobFaction = FactionId.values[4];
    await tester.ensureVisible(find.byKey(const Key('setup-player-faction-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-player-faction-1')));
    await tester.pumpAndSettle();
    final bobName = FactionCatalog.byId(bobFaction).name;
    await tester.ensureVisible(find.text(bobName).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(bobName).last);
    await tester.pumpAndSettle();
    expect(controller.players[1].factionId, bobFaction);

    await tester.tap(find.byKey(const Key('setup-review-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('setup-review-turn-order')), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.byKey(const Key('review-difficulty')), findsOneWidget);
    expect(find.byKey(const Key('review-seed')), findsOneWidget);

    await tester.tap(find.byKey(const Key('setup-start-button')));
    await tester.pumpAndSettle();

    expect(find.byType(NewGamePage), findsNothing);
    expect(find.byType(GamePage), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
      'Alice',
    );
    expect(find.text('Round 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('small windows scroll without overflowing', (tester) async {
    await pumpSetup(tester, size: const Size(420, 700));

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('setup-player-name-1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
