import 'package:ashes_of_the_crown/app/app.dart';
import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/game/presentation/settlement_management_page.dart';
import 'package:ashes_of_the_crown/features/main_menu/presentation/main_menu_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/game_mode_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/join_lobby_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_creation_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/multiplayer_entry_page.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/new_game_page.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../multiplayer/support/fake_multiplayer_sessions.dart';

LobbyCreationConfig _lanHostConfig() => const LobbyCreationConfig(
  lobbyId: 'Aetherion Lobby',
  hostId: 'local-player',
  hostDisplayName: 'Host',
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: 4,
  difficulty: GameDifficulty.medium,
  seed: 2026,
);

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AshesOfTheCrownApp());
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'local hot-seat journey: mode selection, setup, dashboard, management, '
    'turn end and leave',
    (tester) async {
      addTearDown(MultiplayerSessions.reset);
      await pumpApp(tester);

      await tapVisible(tester, find.text(AppStrings.menuMultiplayer));
      expect(find.byType(GameModeSelectionPage), findsOneWidget);

      await tapVisible(tester, find.text(AppStrings.modeLocalHotSeat));
      expect(find.byType(NewGamePage), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('setup-player-faction-0')));
      expect(
        find.byKey(const Key('faction-card-houseElarion')),
        findsOneWidget,
      );
      await tapVisible(
        tester,
        find.byKey(const Key('faction-card-houseElarion')),
      );

      await tester.enterText(
        find.byKey(const Key('setup-player-name-0')),
        'Alice',
      );
      await tester.enterText(
        find.byKey(const Key('setup-player-name-1')),
        'Bob',
      );
      await tester.pumpAndSettle();

      await tapVisible(tester, find.byKey(const Key('setup-review-button')));
      expect(find.byKey(const Key('setup-review-turn-order')), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('Bob'), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('setup-start-button')));
      expect(find.byType(GamePage), findsOneWidget);
      expect(find.byType(NewGamePage), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Alice',
      );

      await tapVisible(tester, find.text(AppStrings.gameManageSettlement));
      expect(find.byType(SettlementManagementPage), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('construct-lumberCamp')));
      expect(find.byKey(const Key('confirm-action-button')), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('confirm-action-button')));
      expect(find.textContaining('Lumber Camp constructed'), findsOneWidget);

      // Ending Alice's turn from management returns to the dashboard for Bob.
      await tapVisible(tester, find.byKey(const Key('end-turn-button')));
      expect(find.byType(SettlementManagementPage), findsNothing);
      expect(find.byType(GamePage), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Bob',
      );

      // Ending Bob's turn resolves round 1 and opens the economic report.
      await tapVisible(tester, find.byKey(const Key('end-turn-button')));
      expect(find.text('Round 1 Complete'), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const Key('economic-report-continue')),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('round-label'))).data,
        'Round 2',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Alice',
      );

      await tapVisible(tester, find.byKey(const Key('leave-game-button')));
      expect(find.text(AppStrings.gameLeaveTitle), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('leave-confirm-button')));
      expect(find.byType(GamePage), findsNothing);
      expect(find.byType(MainMenuPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'multiplayer journey: menu, game mode, host entry, lobby creation, live '
    'LAN lobby and close back to menu',
    (tester) async {
      final factory = FakeMultiplayerSessionFactory(
        hostAddresses: const ['192.168.1.50'],
      );
      MultiplayerSessions.register(factory);
      addTearDown(MultiplayerSessions.reset);
      await pumpApp(tester);

      await tapVisible(tester, find.text(AppStrings.menuMultiplayer));
      expect(find.byType(GameModeSelectionPage), findsOneWidget);

      await tapVisible(tester, find.text(AppStrings.modeOnlineMultiplayer));
      expect(find.byType(MultiplayerEntryPage), findsOneWidget);
      expect(find.text(AppStrings.networkingNoticeTitle), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('multiplayer-host-game')));
      expect(find.byType(LobbyCreationPage), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const Key('lobby-creation-create-button')),
      );
      expect(find.byType(LobbyPage), findsOneWidget);
      expect(find.text('Aetherion Lobby'), findsNWidgets(2));
      expect(find.text('Host (You)'), findsOneWidget);
      expect(find.text(AppStrings.lobbyStatusWaiting), findsOneWidget);
      expect(find.text(AppStrings.lobbyHostingStatus), findsOneWidget);
      expect(find.textContaining('192.168.1.50:40404'), findsOneWidget);
      expect(find.text(AppStrings.networkingNoticeTitle), findsOneWidget);
      expect(
        find.text('At least 2 players are required to start.'),
        findsOneWidget,
      );
      expect(factory.lastHost!.isRunning, isTrue);

      await tapVisible(
        tester,
        find.byKey(const Key('lobby-toggle-ready-button')),
      );
      expect(find.text(AppStrings.lobbyNotReady), findsWidgets);

      await tapVisible(tester, find.byKey(const Key('lobby-close-button')));
      expect(
        find.byKey(const Key('lobby-close-confirm-dialog')),
        findsOneWidget,
      );
      await tapVisible(tester, find.byKey(const Key('lobby-close-confirm')));

      expect(find.byType(LobbyPage), findsNothing);
      expect(find.byType(LobbyCreationPage), findsNothing);
      expect(find.byType(MultiplayerEntryPage), findsNothing);
      expect(find.byType(GameModeSelectionPage), findsNothing);
      expect(find.byType(MainMenuPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LAN join journey: menu, entry, join form, connected client lobby and '
    'leave back to menu',
    (tester) async {
      final factory = FakeMultiplayerSessionFactory();
      final host = factory.createHost(config: _lanHostConfig(), port: 40404);
      await host.start();
      MultiplayerSessions.register(factory);
      addTearDown(MultiplayerSessions.reset);
      await pumpApp(tester);

      await tapVisible(tester, find.text(AppStrings.menuMultiplayer));
      await tapVisible(tester, find.text(AppStrings.modeOnlineMultiplayer));
      expect(find.byType(MultiplayerEntryPage), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('multiplayer-join-game')));
      expect(find.byType(JoinLobbyPage), findsOneWidget);
      expect(find.byKey(const Key('join-lobby-address-field')), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const Key('join-lobby-connect-button')),
      );
      expect(find.byType(JoinLobbyPage), findsNothing);
      expect(find.byType(LobbyPage), findsOneWidget);
      expect(find.text(AppStrings.lobbyClientStatus), findsOneWidget);
      expect(find.text('127.0.0.1:40404'), findsOneWidget);
      expect(find.text('Guest Ruler'), findsWidgets);
      expect(find.byKey(const Key('lobby-leave-button')), findsOneWidget);
      expect(find.byKey(const Key('lobby-start-button')), findsNothing);
      expect(find.byKey(const Key('lobby-settings-panel')), findsNothing);
      expect(
        host.lobbyState.playerById('player-1')!.displayName,
        'Guest Ruler',
      );

      await tapVisible(tester, find.byKey(const Key('lobby-leave-button')));
      expect(
        find.byKey(const Key('lobby-close-confirm-dialog')),
        findsOneWidget,
      );
      await tapVisible(tester, find.byKey(const Key('lobby-close-confirm')));

      expect(find.byType(LobbyPage), findsNothing);
      expect(find.byType(JoinLobbyPage), findsNothing);
      expect(find.byType(MainMenuPage), findsOneWidget);
      expect(host.lobbyState.playerById('player-1'), isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
