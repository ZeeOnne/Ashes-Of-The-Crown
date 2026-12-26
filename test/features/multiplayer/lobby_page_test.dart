import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/features/game/presentation/game_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/application/lobby_controller.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_page.dart';
import 'package:ashes_of_the_crown/features/new_game/presentation/widgets/faction_picker.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_multiplayer_sessions.dart';

const String _hostId = 'local-player';

LobbyCreationConfig _config({
  String lobbyId = 'test-lobby',
  String hostDisplayName = 'Host',
  int maxPlayers = 8,
}) => LobbyCreationConfig(
  lobbyId: lobbyId,
  hostId: _hostId,
  hostDisplayName: hostDisplayName,
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: maxPlayers,
  difficulty: GameDifficulty.medium,
  seed: 2026,
);

/// A waiting lobby where the host and a rival are ready with factions.
LobbyState _readyTwoPlayerState() {
  final state = Lobby.create(_config(maxPlayers: 2));
  final withRival = Lobby.addPlayer(state, 'rival', 'Rival');
  final withFactions = Lobby.assignFaction(
    Lobby.assignFaction(withRival, _hostId, FactionId.houseValtherion),
    'rival',
    FactionId.houseDravenhold,
  );
  return Lobby.setReady(
    Lobby.setReady(withFactions, _hostId, true),
    'rival',
    true,
  );
}

Future<LobbyController> pumpLobby(
  WidgetTester tester, {
  LobbyController? controller,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final active = controller ?? LobbyController(config: _config());
  addTearDown(active.dispose);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: LobbyPage(controller: active),
    ),
  );
  await tester.pumpAndSettle();
  return active;
}

void main() {
  group('LobbyPage', () {
    testWidgets('displays lobby identity, host, slots and status', (
      tester,
    ) async {
      await pumpLobby(tester);

      expect(find.text('test-lobby'), findsNWidgets(2));
      expect(find.byKey(const Key('lobby-id-row')), findsOneWidget);
      expect(find.text('Host (You)'), findsOneWidget);
      expect(find.text(AppStrings.lobbyPlayerCount(1, 8)), findsOneWidget);
      expect(find.text(AppStrings.lobbyStatusWaiting), findsOneWidget);
      expect(find.text(AppStrings.networkingNoticeTitle), findsOneWidget);
      expect(find.text(AppStrings.networkingUnavailable), findsNothing);
      expect(find.byKey(const Key('lobby-connection-row')), findsNothing);
      expect(
        find.byKey(const Key('lobby-player-row-local-player')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('lobby-slot-local-player')), findsOneWidget);
      expect(find.text(AppStrings.lobbyEmptySlot), findsNWidgets(7));
    });

    testWidgets('shows the host faction picker and readiness toggle', (
      tester,
    ) async {
      await pumpLobby(tester);

      expect(
        find.byKey(const Key('lobby-player-faction-picker')),
        findsOneWidget,
      );
      expect(find.text(AppStrings.lobbyReady), findsOneWidget);

      await tester.tap(find.byKey(const Key('lobby-toggle-ready-button')));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.lobbyNotReady), findsOneWidget);

      await tester.tap(find.byKey(const Key('lobby-toggle-ready-button')));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.lobbyReady), findsOneWidget);
    });

    testWidgets('start is blocked until preconditions are met', (tester) async {
      await pumpLobby(tester);

      final start = tester.widget<GameButton>(
        find.byKey(const Key('lobby-start-button')),
      );
      expect(start.onPressed, isNull);
      expect(
        find.text('At least 2 players are required to start.'),
        findsOneWidget,
      );
    });

    testWidgets('close lobby transitions to closed through the dialog', (
      tester,
    ) async {
      final controller = await pumpLobby(tester);

      await tester.tap(find.byKey(const Key('lobby-close-button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Closing the lobby returns you to the main menu.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('lobby-close-confirm')));
      await tester.pumpAndSettle();
      expect(controller.state.status, LobbyStatus.closed);
    });

    testWidgets('starting a ready lobby opens the game', (tester) async {
      final controller = LobbyController(
        config: _config(maxPlayers: 2),
        state: _readyTwoPlayerState(),
      );
      await pumpLobby(tester, controller: controller);

      expect(find.byKey(const Key('lobby-start-button')), findsOneWidget);
      final start = tester.widget<GameButton>(
        find.byKey(const Key('lobby-start-button')),
      );
      expect(start.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('lobby-start-button')));
      await tester.pumpAndSettle();

      expect(controller.state.status, LobbyStatus.started);
      expect(controller.canStart, isFalse);
      expect(controller.startGame(), isNull);
      expect(find.byType(GamePage), findsOneWidget);
    });

    testWidgets('creates and disposes its own controller from inputs', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final config = _config(lobbyId: 'owned-lobby');
      final state = Lobby.create(config);
      await tester.pumpWidget(
        MaterialApp(
          home: LobbyPage(config: config, initialState: state),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('owned-lobby'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('lobby-toggle-ready-button')));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.lobbyNotReady), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the local player row is editable', (tester) async {
      final controller = LobbyController(
        config: _config(maxPlayers: 2),
        state: _readyTwoPlayerState(),
      );
      await pumpLobby(tester, controller: controller);

      expect(
        find.byKey(const Key('lobby-player-faction-picker')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('lobby-player-readiness-toggle')),
        findsOneWidget,
      );

      final rivalRow = find.byKey(const Key('lobby-player-row-rival'));
      expect(rivalRow, findsOneWidget);
      final rivalPicker = tester.widget<FactionPicker>(
        find.descendant(of: rivalRow, matching: find.byType(FactionPicker)),
      );
      expect(rivalPicker.enabled, isFalse);
      final rivalButton = tester.widget<GameButton>(
        find.descendant(of: rivalRow, matching: find.byType(GameButton)),
      );
      expect(rivalButton.onPressed, isNull);
    });

    testWidgets('back navigation confirms before closing and returns home', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = LobbyController(config: _config());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open-lobby'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LobbyPage(controller: controller),
                    ),
                  ),
                  child: const Text('home'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-lobby')));
      await tester.pumpAndSettle();

      // System back triggers the close confirmation instead of popping.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('lobby-close-confirm-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('lobby-close-cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(LobbyPage), findsOneWidget);
      expect(controller.isClosed, isFalse);

      // Header back uses the same flow and returns to the first route.
      await tester.tap(find.byKey(const Key('lobby-back-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('lobby-close-confirm-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('lobby-close-confirm')));
      await tester.pumpAndSettle();
      expect(controller.isClosed, isTrue);
      expect(find.byType(LobbyPage), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('failed close shows the domain error and stays on the page', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = LobbyController(
        config: _config(),
        state: Lobby.create(_config()).copyWith(status: LobbyStatus.closed),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open-closed-lobby'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LobbyPage(controller: controller),
                    ),
                  ),
                  child: const Text('home'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-closed-lobby')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('lobby-close-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lobby-close-confirm')));
      await tester.pumpAndSettle();

      expect(controller.error, contains('The lobby is closed.'));
      expect(find.byType(LobbyPage), findsOneWidget);
      expect(find.text('The lobby is closed.'), findsWidgets);
    });

    testWidgets(
      'hosted LAN lobby shows address, port, status and live roster',
      (tester) async {
        final factory = FakeMultiplayerSessionFactory(
          hostAddresses: const ['192.168.1.50', '10.0.0.8'],
        );
        final config = _config(maxPlayers: 3);
        final host = factory.createHost(config: config, port: 40404);
        await host.start();
        final controller = LobbyController(config: config, hostSession: host);
        await pumpLobby(tester, controller: controller);

        expect(find.byKey(const Key('lobby-connection-row')), findsOneWidget);
        expect(find.textContaining('192.168.1.50:40404'), findsOneWidget);
        expect(find.textContaining('10.0.0.8:40404'), findsOneWidget);
        expect(find.text(AppStrings.lobbyHostingStatus), findsOneWidget);
        expect(find.text(AppStrings.lobbyHostingHint), findsOneWidget);
        expect(find.byKey(const Key('lobby-settings-panel')), findsOneWidget);
        expect(find.byKey(const Key('lobby-close-button')), findsOneWidget);

        // A guest joining the hosted server appears live in the roster.
        final guest = factory.createClient();
        addTearDown(guest.dispose);
        final joined = await guest.connect(
          host: '127.0.0.1',
          port: 40404,
          displayName: 'Guest',
        );
        expect(joined.accepted, isTrue);
        expect(guest.localPlayerId, 'player-1');
        await tester.pumpAndSettle();

        expect(find.text(AppStrings.lobbyPlayerCount(2, 3)), findsOneWidget);
        expect(
          find.byKey(const Key('lobby-player-row-player-1')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('lobby-kick-player-1')), findsOneWidget);
        expect(find.text('Guest'), findsWidgets);

        // Removing the guest from the host closes their connection.
        await tester.tap(find.byKey(const Key('lobby-kick-player-1')));
        await tester.pumpAndSettle();
        expect(host.lobbyState.playerById('player-1'), isNull);
        expect(guest.isConnected, isFalse);
        expect(
          find.byKey(const Key('lobby-player-row-player-1')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'client lobby shows live host updates and only controls its own row',
      (tester) async {
        final factory = FakeMultiplayerSessionFactory();
        final config = _config(maxPlayers: 3);
        final host = factory.createHost(config: config, port: 40404);
        await host.start();
        final client = factory.createClient();
        final joined = await client.connect(
          host: '127.0.0.1',
          port: 40404,
          displayName: 'Guest',
        );
        expect(joined.accepted, isTrue);
        final controller = LobbyController(clientSession: client);
        await pumpLobby(tester, controller: controller);

        expect(find.byKey(const Key('lobby-connection-row')), findsOneWidget);
        expect(find.text('127.0.0.1:40404'), findsOneWidget);
        expect(find.text(AppStrings.lobbyClientStatus), findsOneWidget);
        expect(find.text(AppStrings.lobbyClientHint), findsOneWidget);
        expect(find.byKey(const Key('lobby-settings-panel')), findsNothing);
        expect(find.byKey(const Key('lobby-start-button')), findsNothing);
        expect(find.byKey(const Key('lobby-leave-button')), findsOneWidget);
        expect(find.byKey(const Key('lobby-close-button')), findsNothing);
        expect(find.byKey(const Key('lobby-kick-local-player')), findsNothing);

        // Only the client's own row is editable; the host row is read-only.
        final localRow = find.byKey(const Key('lobby-player-row-player-1'));
        expect(
          find.descendant(
            of: localRow,
            matching: find.byKey(const Key('lobby-player-choose-faction')),
          ),
          findsOneWidget,
        );
        final hostRow = find.byKey(const Key('lobby-player-row-local-player'));
        final hostPicker = tester.widget<FactionPicker>(
          find.descendant(of: hostRow, matching: find.byType(FactionPicker)),
        );
        expect(hostPicker.enabled, isFalse);

        // Choosing a faction goes to the authoritative host and comes back.
        await tester.tap(find.byKey(const Key('lobby-player-choose-faction')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('lobby-faction-list-houseDravenhold')),
        );
        await tester.pumpAndSettle();
        expect(
          host.lobbyState.playerById('player-1')!.factionId,
          FactionId.houseDravenhold,
        );
        expect(controller.localPlayer!.factionId, FactionId.houseDravenhold);

        // Readiness is also applied by the host and broadcast back.
        await tester.tap(find.byKey(const Key('lobby-toggle-ready-button')));
        await tester.pumpAndSettle();
        expect(host.lobbyState.playerById('player-1')!.ready, isTrue);
        final refreshedLocalRow = find.byKey(
          const Key('lobby-player-row-player-1'),
        );
        expect(
          find.descendant(
            of: refreshedLocalRow,
            matching: find.text(AppStrings.lobbyReady),
          ),
          findsOneWidget,
        );

        // Host settings changes reach the client lobby live.
        await host.updateSettings(
          host.localPlayerId,
          host.lobbyState.settings.copyWith(maxPlayers: 2),
        );
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.lobbyPlayerCount(2, 2)), findsOneWidget);

        // Host-only actions attempted by a client are rejected.
        controller.updateSettings(maxPlayers: 3);
        await tester.pumpAndSettle();
        expect(controller.error, 'Only the host can change lobby settings.');
        expect(
          find.text('Only the host can change lobby settings.'),
          findsWidgets,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        controller.removePlayer('local-player');
        await tester.pumpAndSettle();
        expect(
          controller.error,
          'Only the host can remove players from the lobby.',
        );
        expect(host.lobbyState.playerCount, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('client leaving the lobby returns home and frees its slot', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final factory = FakeMultiplayerSessionFactory();
      final config = _config(maxPlayers: 3);
      final host = factory.createHost(config: config, port: 40404);
      await host.start();
      final client = factory.createClient();
      await client.connect(
        host: '127.0.0.1',
        port: 40404,
        displayName: 'Guest',
      );
      final controller = LobbyController(clientSession: client);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open-lobby'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LobbyPage(controller: controller),
                    ),
                  ),
                  child: const Text('home'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-lobby')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('lobby-leave-button')));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.lobbyLeaveConfirmBody), findsOneWidget);
      await tester.tap(find.byKey(const Key('lobby-close-confirm')));
      await tester.pumpAndSettle();

      expect(find.byType(LobbyPage), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(controller.isClosed, isTrue);
      expect(host.lobbyState.playerById('player-1'), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('client sees a session-ended dialog when the host removes it', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final factory = FakeMultiplayerSessionFactory();
      final config = _config(maxPlayers: 3);
      final host = factory.createHost(config: config, port: 40404);
      await host.start();
      final client = factory.createClient();
      await client.connect(
        host: '127.0.0.1',
        port: 40404,
        displayName: 'Guest',
      );
      final controller = LobbyController(clientSession: client);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open-lobby'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LobbyPage(controller: controller),
                    ),
                  ),
                  child: const Text('home'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-lobby')));
      await tester.pumpAndSettle();

      await host.removePlayer(host.localPlayerId, 'player-1');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('lobby-session-ended-dialog')),
        findsOneWidget,
      );
      expect(find.text('The host removed you from the lobby.'), findsWidgets);

      await tester.tap(find.byKey(const Key('lobby-session-ended-return')));
      await tester.pumpAndSettle();
      expect(find.byType(LobbyPage), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('host starting a networked lobby opens the game dashboard', (
      tester,
    ) async {
      final factory = FakeMultiplayerSessionFactory();
      final config = _config(maxPlayers: 2);
      final host = factory.createHost(config: config, port: 40404);
      await host.start();
      final client = factory.createClient();
      addTearDown(client.dispose);
      await client.connect(
        host: '127.0.0.1',
        port: 40404,
        displayName: 'Guest',
      );
      await client.assignFaction(FactionId.houseDravenhold);
      await client.setReady(true);
      await host.setReady(host.localPlayerId, true);

      final controller = LobbyController(config: config, hostSession: host);
      await pumpLobby(tester, controller: controller);

      final start = tester.widget<GameButton>(
        find.byKey(const Key('lobby-start-button')),
      );
      expect(start.onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('lobby-start-button')));
      await tester.pumpAndSettle();

      expect(find.byType(GamePage), findsOneWidget);
      expect(controller.startedGameState, isNotNull);
      expect(find.byKey(const Key('game-waiting-banner')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Host',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('client lobby follows the host start and live turn changes', (
      tester,
    ) async {
      final factory = FakeMultiplayerSessionFactory();
      final config = _config(maxPlayers: 2);
      final host = factory.createHost(config: config, port: 40404);
      addTearDown(host.dispose);
      await host.start();
      final client = factory.createClient();
      addTearDown(client.dispose);
      await client.connect(
        host: '127.0.0.1',
        port: 40404,
        displayName: 'Guest',
      );
      await client.assignFaction(FactionId.houseDravenhold);
      await client.setReady(true);
      await host.setReady(host.localPlayerId, true);

      final controller = LobbyController(clientSession: client);
      await pumpLobby(tester, controller: controller);
      expect(find.byKey(const Key('lobby-start-button')), findsNothing);

      // The host starts the game; the client's lobby opens the dashboard
      // automatically and waits because the host is the active ruler.
      final started = await host.startGame(host.localPlayerId);
      expect(started.accepted, isTrue);
      await tester.pumpAndSettle();

      expect(find.byType(GamePage), findsOneWidget);
      expect(controller.startedGameState, isNotNull);
      expect(controller.startedGameState!.activePlayerId, host.localPlayerId);
      expect(find.byKey(const Key('game-waiting-banner')), findsOneWidget);
      expect(find.text(AppStrings.gameWaitingForTurn('Host')), findsOneWidget);
      expect(
        tester
            .widget<GameButton>(find.byKey(const Key('end-turn-button')))
            .onPressed,
        isNull,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Host',
      );

      // Once the host ends the turn, the client becomes active and can act.
      final ended = await host.submitGameCommand(
        host.localPlayerId,
        const GameCommandRequest.endTurn(),
      );
      expect(ended.accepted, isTrue);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('game-waiting-banner')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('active-player-name'))).data,
        'Guest',
      );
      expect(
        tester
            .widget<GameButton>(find.byKey(const Key('end-turn-button')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
