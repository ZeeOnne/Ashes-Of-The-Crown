import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_creation_page.dart';
import 'package:ashes_of_the_crown/features/multiplayer/presentation/lobby_page.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_multiplayer_sessions.dart';

void main() {
  Future<FakeMultiplayerSessionFactory> pumpCreation(
    WidgetTester tester, {
    FakeMultiplayerSessionFactory? factory,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final active = factory ?? FakeMultiplayerSessionFactory();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LobbyCreationPage(sessionFactory: active),
      ),
    );
    await tester.pumpAndSettle();
    return active;
  }

  Future<void> tapCreate(WidgetTester tester) async {
    final button = find.byKey(const Key('lobby-creation-create-button'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Finder field(Key key) =>
      find.descendant(of: find.byKey(key), matching: find.byType(TextField));

  testWidgets('rejects out-of-range seed and empty identity fields', (
    tester,
  ) async {
    final factory = await pumpCreation(tester);

    await tester.enterText(
      find.byKey(const Key('lobby-creation-seed-field')),
      '4294967296',
    );
    await tapCreate(tester);
    expect(
      find.text(
        'Seed must be between -2147483648 and 4294967295; '
        'received 4294967296.',
      ),
      findsOneWidget,
    );
    expect(find.byType(LobbyCreationPage), findsOneWidget);
    expect(find.byType(LobbyPage), findsNothing);

    await tester.enterText(
      find.byKey(const Key('lobby-creation-seed-field')),
      '2026',
    );
    await tester.enterText(field(const Key('lobby-creation-name-field')), ' ');
    await tapCreate(tester);
    expect(find.text('Lobby id must not be empty.'), findsOneWidget);
    expect(find.byType(LobbyPage), findsNothing);

    await tester.enterText(
      field(const Key('lobby-creation-name-field')),
      'Test Lobby',
    );
    await tester.enterText(field(const Key('lobby-creation-host-field')), ' ');
    await tapCreate(tester);
    expect(find.text('Host display name must not be empty.'), findsOneWidget);
    expect(find.byType(LobbyPage), findsNothing);
    expect(factory.requestedPorts, isEmpty);
  });

  testWidgets('rejects a missing or out-of-range port before binding', (
    tester,
  ) async {
    final factory = await pumpCreation(tester);
    final portField = field(const Key('lobby-creation-port-field'));

    await tester.enterText(portField, 'not-a-port');
    await tapCreate(tester);
    expect(
      find.text('Port must be a whole number between 1 and 65535.'),
      findsOneWidget,
    );
    expect(find.byType(LobbyPage), findsNothing);

    await tester.enterText(portField, '70000');
    await tapCreate(tester);
    expect(
      find.text('Port must be a whole number between 1 and 65535.'),
      findsOneWidget,
    );
    expect(factory.requestedPorts, isEmpty);
  });

  testWidgets('valid creation starts the LAN server and opens the live lobby', (
    tester,
  ) async {
    final factory = FakeMultiplayerSessionFactory(
      hostAddresses: const ['192.168.1.50'],
    );
    await pumpCreation(tester, factory: factory);

    await tapCreate(tester);

    expect(find.byType(LobbyCreationPage), findsNothing);
    expect(find.byType(LobbyPage), findsOneWidget);
    expect(find.text('Aetherion Lobby'), findsNWidgets(2));
    expect(find.text('Host (You)'), findsOneWidget);
    expect(find.text(AppStrings.lobbyHostingStatus), findsOneWidget);
    expect(find.textContaining('192.168.1.50:40404'), findsOneWidget);
    expect(find.byKey(const Key('lobby-connection-row')), findsOneWidget);
    expect(find.byKey(const Key('lobby-server-status')), findsOneWidget);
    expect(find.text(AppStrings.lobbyHostingHint), findsOneWidget);

    expect(factory.requestedPorts, [defaultLanPort]);
    final host = factory.lastHost!;
    expect(host.isRunning, isTrue);
    expect(host.port, defaultLanPort);
    expect(host.addresses, ['192.168.1.50']);
    expect(host.localPlayerId, 'local-player');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows the server error and stays on the form when binding fails',
    (tester) async {
      final factory = FakeMultiplayerSessionFactory(
        hostStartResult: MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.connectionFailed,
          'Port 40404 is already in use.',
        ),
      );
      await pumpCreation(tester, factory: factory);

      await tapCreate(tester);

      expect(find.byType(LobbyCreationPage), findsOneWidget);
      expect(find.byType(LobbyPage), findsNothing);
      expect(find.text('Port 40404 is already in use.'), findsOneWidget);
      expect(
        find.byKey(const Key('lobby-creation-starting-progress')),
        findsNothing,
      );
      expect(factory.lastHost!.isRunning, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
