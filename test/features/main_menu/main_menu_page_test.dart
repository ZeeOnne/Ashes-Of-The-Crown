import 'dart:io' show Platform;

import 'package:ashes_of_the_crown/app/app.dart';
import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/main_menu/presentation/widgets/menu_button.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/game_mode_page.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/new_game_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const desktopSize = Size(1280, 720);
  const menuLabels = [
    AppStrings.menuNewGame,
    AppStrings.menuLoadGame,
    AppStrings.menuMultiplayer,
    AppStrings.menuSettings,
    AppStrings.menuExit,
  ];

  Future<void> pumpApp(WidgetTester tester, {Size size = desktopSize}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AshesOfTheCrownApp());
    await tester.pumpAndSettle();
  }

  testWidgets('shows the title, tagline, version, and five menu actions', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text(AppStrings.titleTop), findsOneWidget);
    expect(find.text(AppStrings.titleMiddle), findsOneWidget);
    expect(find.text(AppStrings.titleBottom), findsOneWidget);
    expect(find.text(AppStrings.tagline), findsOneWidget);
    expect(find.text('${AppStrings.versionLabel} 1.0.0'), findsOneWidget);

    for (final label in menuLabels) {
      expect(find.widgetWithText(MenuButton, label), findsOneWidget);
    }
    expect(find.byType(MenuButton), findsNWidgets(menuLabels.length));
  });

  testWidgets('exposes the title as a single heading for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester);

    expect(find.bySemanticsLabel(AppStrings.appTitle), findsOneWidget);

    // Semantics handles must be released within the test body.
    semantics.dispose();
  });

  testWidgets('unavailable actions explain their status in a notice', (
    tester,
  ) async {
    await pumpApp(tester);

    const unavailable = [AppStrings.menuLoadGame, AppStrings.menuSettings];

    for (final label in unavailable) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text(AppStrings.featureUnavailable(label)),
        findsOneWidget,
        reason: '$label should report that it is unavailable.',
      );

      // Let the notice time out before checking the next action.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }
  });

  testWidgets('Exit asks the platform to close the application', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      if (call.method == 'System.exitApplication') {
        return <String, Object?>{'response': 'exit'};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pumpApp(tester);
    await tester.tap(find.text(AppStrings.menuExit));
    await tester.pump();

    if (Platform.isAndroid || Platform.isIOS) {
      expect(calls.map((call) => call.method), contains('SystemNavigator.pop'));
    } else {
      final exitCalls = calls
          .where((call) => call.method == 'System.exitApplication')
          .toList();
      expect(exitCalls, hasLength(1));
      expect(exitCalls.single.arguments, <String, Object?>{
        'type': 'required',
        'exitCode': 0,
      });
    }
  });

  testWidgets('New Game is focused on launch and activates from the keyboard', (
    tester,
  ) async {
    await pumpApp(tester);

    final newGame = tester.widget<MenuButton>(
      find.widgetWithText(MenuButton, AppStrings.menuNewGame),
    );
    expect(newGame.autofocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byType(NewGamePage), findsOneWidget);
    expect(find.text(AppStrings.setupConfigureTitle), findsOneWidget);
  });

  testWidgets('Multiplayer opens the game mode selection screen', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text(AppStrings.menuMultiplayer));
    await tester.pumpAndSettle();

    expect(find.byType(GameModeSelectionPage), findsOneWidget);
    expect(find.text(AppStrings.gameModeTitle), findsOneWidget);
  });

  testWidgets('fits small windows by scrolling instead of overflowing', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(360, 640));

    expect(tester.takeException(), isNull);
    for (final label in menuLabels) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.ensureVisible(find.text(AppStrings.menuExit));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
