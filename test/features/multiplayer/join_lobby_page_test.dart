import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/game/presentation/widgets/game_button.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/join_lobby_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_page.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_multiplayer_sessions.dart';

LobbyCreationConfig _hostConfig() => const LobbyCreationConfig(
  lobbyId: 'lan-lobby',
  hostId: 'local-player',
  hostDisplayName: 'Host',
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: 4,
  difficulty: GameDifficulty.medium,
  seed: 2026,
);

void main() {
  Future<void> pumpJoin(
    WidgetTester tester, {
    FakeMultiplayerSessionFactory? factory,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: JoinLobbyPage(sessionFactory: factory),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(TextField),
  );

  Future<void> tapConnect(WidgetTester tester) async {
    final button = find.byKey(const Key('join-lobby-connect-button'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
  }

  testWidgets('validates address, port and ruler name before connecting', (
    tester,
  ) async {
    final factory = FakeMultiplayerSessionFactory();
    await pumpJoin(tester, factory: factory);

    await tester.enterText(field('join-lobby-address-field'), ' ');
    await tapConnect(tester);
    await tester.pumpAndSettle();
    expect(find.text('Enter the host\'s IP address.'), findsOneWidget);
    expect(find.byType(JoinLobbyPage), findsOneWidget);

    await tester.enterText(field('join-lobby-address-field'), '127.0.0.1');
    await tester.enterText(field('join-lobby-port-field'), '70000');
    await tapConnect(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Port must be a whole number between 1 and 65535.'),
      findsOneWidget,
    );

    await tester.enterText(field('join-lobby-port-field'), '40404');
    await tester.enterText(field('join-lobby-name-field'), '');
    await tapConnect(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Enter your ruler name (1 to 40 characters).'),
      findsOneWidget,
    );
    expect(find.byType(LobbyPage), findsNothing);
    expect(factory.lastHost, isNull);
  });

  testWidgets('shows a useful error and stays on the form when joining fails', (
    tester,
  ) async {
    final factory = FakeMultiplayerSessionFactory(
      connectResult: MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'The host at 127.0.0.1:40404 refused the connection.',
      ),
    );
    await pumpJoin(tester, factory: factory);

    await tapConnect(tester);
    await tester.pumpAndSettle();

    expect(find.byType(JoinLobbyPage), findsOneWidget);
    expect(find.byType(LobbyPage), findsNothing);
    expect(
      find.text('The host at 127.0.0.1:40404 refused the connection.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('join-lobby-progress')), findsNothing);
    final button = tester.widget<GameButton>(
      find.byKey(const Key('join-lobby-connect-button')),
    );
    expect(button.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows progress while connecting and joins the host lobby', (
    tester,
  ) async {
    final factory = FakeMultiplayerSessionFactory(
      connectDelay: const Duration(milliseconds: 300),
    );
    final host = factory.createHost(config: _hostConfig(), port: 40404);
    await host.start();
    await pumpJoin(tester, factory: factory);

    await tester.enterText(field('join-lobby-name-field'), 'Guest Ruler');
    await tapConnect(tester);
    await tester.pump();

    expect(find.byKey(const Key('join-lobby-progress')), findsOneWidget);
    expect(find.text(AppStrings.joinConnecting), findsOneWidget);
    final connecting = tester.widget<GameButton>(
      find.byKey(const Key('join-lobby-connect-button')),
    );
    expect(connecting.onPressed, isNull);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byType(JoinLobbyPage), findsNothing);
    expect(find.byType(LobbyPage), findsOneWidget);
    expect(find.text(AppStrings.lobbyClientStatus), findsOneWidget);
    expect(find.text('127.0.0.1:40404'), findsOneWidget);
    expect(find.byKey(const Key('lobby-player-row-player-1')), findsOneWidget);
    expect(host.lobbyState.playerById('player-1')!.displayName, 'Guest Ruler');
    expect(tester.takeException(), isNull);
  });

  testWidgets('back button returns to the previous screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open-join'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const JoinLobbyPage(),
                  ),
                ),
                child: const Text('home'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-join')));
    await tester.pumpAndSettle();
    expect(find.byType(JoinLobbyPage), findsOneWidget);

    await tester.tap(find.byKey(const Key('join-lobby-back-button')));
    await tester.pumpAndSettle();
    expect(find.byType(JoinLobbyPage), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
