import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/game_mode_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/join_lobby_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/multiplayer_entry_page.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/new_game_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(debugShowCheckedModeBanner: false, home: page),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows both game mode options with medieval styling', (
    tester,
  ) async {
    await pumpPage(tester, const GameModeSelectionPage());

    expect(find.text(AppStrings.gameModeTitle), findsOneWidget);
    expect(find.text(AppStrings.modeLocalHotSeat), findsOneWidget);
    expect(find.text(AppStrings.modeOnlineMultiplayer), findsOneWidget);
    expect(find.text(AppStrings.modeLocalHotSeatDetail(2, 8)), findsOneWidget);
    expect(
      find.text(AppStrings.modeOnlineMultiplayerDetail(8)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Local Hot-seat opens the New Game wizard', (tester) async {
    await pumpPage(tester, const GameModeSelectionPage());

    await tester.tap(find.text(AppStrings.modeLocalHotSeat));
    await tester.pumpAndSettle();

    expect(find.byType(NewGamePage), findsOneWidget);
    expect(find.text(AppStrings.setupConfigureTitle), findsOneWidget);
  });

  testWidgets('Online Multiplayer opens the host/join entry screen', (
    tester,
  ) async {
    await pumpPage(tester, const GameModeSelectionPage());

    await tester.tap(find.text(AppStrings.modeOnlineMultiplayer));
    await tester.pumpAndSettle();

    expect(find.byType(MultiplayerEntryPage), findsOneWidget);
  });

  testWidgets('Multiplayer entry offers direct LAN hosting and joining', (
    tester,
  ) async {
    await pumpPage(tester, const MultiplayerEntryPage());

    expect(find.text(AppStrings.networkingNoticeTitle), findsOneWidget);
    expect(find.text(AppStrings.networkingNoticeDetail), findsOneWidget);
    expect(find.text(AppStrings.networkingUnavailable), findsNothing);

    expect(find.byKey(const Key('multiplayer-host-game')), findsOneWidget);
    expect(find.byKey(const Key('multiplayer-join-game')), findsOneWidget);

    // Joining opens the IP/port connection form.
    await tester.tap(find.byKey(const Key('multiplayer-join-game')));
    await tester.pumpAndSettle();
    expect(find.byType(JoinLobbyPage), findsOneWidget);
    expect(find.byKey(const Key('join-lobby-address-field')), findsOneWidget);
    expect(find.byKey(const Key('join-lobby-port-field')), findsOneWidget);
    expect(find.byKey(const Key('join-lobby-connect-button')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
