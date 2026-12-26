import 'package:ashes_of_the_crown/core/localization/app_strings.dart';
import 'package:ashes_of_the_crown/features/new_game/application/new_game_controller.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NewGameController defaults', () {
    test('starts with two human players, medium difficulty, and seed 2026', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(controller.difficulty, GameDifficulty.medium);
      expect(controller.playerCount, 2);
      expect(controller.seedText, '2026');
      expect(controller.seed, 2026);
      expect(controller.players[0].factionId, FactionId.values[0]);
      expect(controller.players[1].factionId, FactionId.values[1]);
      expect(controller.isReviewing, isFalse);
      expect(controller.isValid, isTrue);
      expect(controller.validationErrors, isEmpty);

      final configuration = controller.buildConfiguration();
      expect(configuration, isNotNull);
      expect(configuration!.difficulty, GameDifficulty.medium);
      expect(configuration.seed, 2026);
      expect(configuration.players.map((player) => player.id), ['p1', 'p2']);
      expect(
        configuration.players.every(
          (player) => player.controller == PlayerController.human,
        ),
        isTrue,
      );
    });

    test('startGame initializes an immutable game state in round 1', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      final state = controller.startGame();
      expect(state, isNotNull);
      expect(state!.round, 1);
      expect(state.activePlayerIndex, 0);
      expect(state.activePlayer.displayName, 'Player 1');
      expect(state.players, hasLength(2));
      expect(state.difficulty, GameDifficulty.medium);
      expect(state.seed, 2026);
      expect(state.activePlayer.factionId, FactionId.values[0]);
      expect(controller.startError, isNull);
    });
  });

  group('NewGameController configuration', () {
    test('setDifficulty updates the draft and notifies listeners', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.setDifficulty(GameDifficulty.hard);
      expect(controller.difficulty, GameDifficulty.hard);
      expect(notifications, 1);

      controller.setDifficulty(GameDifficulty.hard);
      expect(notifications, 1);

      expect(controller.buildConfiguration()!.difficulty, GameDifficulty.hard);
    });

    test('player count stays within 2 to 8 and assigns unused factions', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(controller.setPlayerCount(1), isFalse);
      expect(controller.playerCount, 2);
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
      expect(controller.canDecreasePlayers, isTrue);
      expect(controller.isValid, isTrue);

      expect(controller.setPlayerCount(4), isTrue);
      expect(controller.playerCount, 4);
      expect(controller.players[3].factionId, FactionId.values[3]);

      expect(controller.setPlayerCount(2), isTrue);
      expect(controller.canDecreasePlayers, isFalse);

      // Rows added back keep unique factions.
      expect(controller.setPlayerCount(3), isTrue);
      expect(controller.players[2].factionId, FactionId.values[2]);
    });

    test('adding a player after a faction swap still finds a free faction', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(controller.setFaction(0, FactionId.values[3]), isTrue);
      expect(controller.setPlayerCount(3), isTrue);

      final factions = controller.players
          .map((player) => player.factionId)
          .toSet();
      expect(factions, hasLength(3));
      expect(controller.players[2].factionId, FactionId.values[0]);
    });

    test('duplicate factions are rejected and leave the draft unchanged', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(
        controller.setFaction(1, controller.players[0].factionId),
        isFalse,
      );
      expect(controller.players[1].factionId, FactionId.values[1]);
      expect(notifications, 0);
      expect(controller.hasDuplicateFactions, isFalse);
      expect(controller.isFactionTakenByOther(1, FactionId.values[0]), isTrue);
      expect(controller.isFactionTakenByOther(0, FactionId.values[0]), isFalse);
      expect(
        controller.holderOfFaction(FactionId.values[0], exceptIndex: 0),
        isNull,
      );
      expect(
        controller.holderOfFaction(FactionId.values[0], exceptIndex: 1),
        0,
      );

      final free = FactionId.values[5];
      expect(controller.setFaction(0, free), isTrue);
      expect(controller.players[0].factionId, free);
      expect(controller.players[1].factionId, FactionId.values[1]);
      expect(controller.setFaction(7, free), isFalse);
      expect(notifications, 1);
    });

    test('empty display names block review and starting until fixed', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      controller.setDisplayName(1, '   ');
      expect(controller.nameErrorFor(1), isNotNull);
      expect(controller.isValid, isFalse);
      expect(controller.buildConfiguration(), isNull);
      expect(controller.validationErrors, isNotEmpty);

      expect(controller.goToReview(), isFalse);
      expect(controller.isReviewing, isFalse);

      final failed = controller.startGame();
      expect(failed, isNull);
      expect(controller.startError, AppStrings.playerNameRequiredError(2));

      controller.setDisplayName(1, '  Bob  ');
      expect(controller.nameErrorFor(1), isNull);
      expect(controller.isValid, isTrue);
      expect(controller.buildConfiguration()!.players[1].displayName, 'Bob');
      expect(controller.startError, isNull);
    });
  });

  group('NewGameController seed handling', () {
    test('accepts negative and maximum 32-bit unsigned seeds', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      controller.setSeedText('-2147483648');
      expect(controller.seed, -2147483648);
      expect(controller.seedError, isNull);

      controller.setSeedText('4294967295');
      expect(controller.seed, 4294967295);
      expect(controller.seedError, isNull);

      controller.setSeedText('0');
      expect(controller.seed, 0);
      expect(controller.seedError, isNull);

      controller.setSeedText('  42  ');
      expect(controller.seed, 42);
      expect(controller.seedError, isNull);
    });

    test('rejects empty, non-numeric, and out-of-range seed text', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      controller.setSeedText('');
      expect(controller.seedError, AppStrings.seedRequiredError);
      expect(controller.seed, isNull);

      for (final text in ['abc', '12.5', '1 2', '4294967296', '-2147483649']) {
        controller.setSeedText(text);
        expect(controller.seed, isNull, reason: text);
        expect(
          controller.seedError,
          AppStrings.seedInvalidError(
            NewGameController.minSeed,
            NewGameController.maxSeed,
          ),
          reason: text,
        );
        expect(controller.isValid, isFalse);
      }

      controller.setSeedText('77');
      expect(controller.isValid, isTrue);
    });

    test('generateSeed uses the injected generator and updates the text', () {
      final controller = NewGameController(generateSeed: () => 424242);
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      final generated = controller.generateSeed();
      expect(generated, 424242);
      expect(controller.seedText, '424242');
      expect(controller.seed, 424242);
      expect(notifications, 1);
    });
  });

  group('NewGameController review flow', () {
    test('goToReview, backToEdit, and startGame follow the draft', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);

      expect(controller.goToReview(), isTrue);
      expect(controller.isReviewing, isTrue);

      controller.backToEdit();
      expect(controller.isReviewing, isFalse);

      controller.setDisplayName(0, 'Alice');
      controller.setDisplayName(1, 'Bob');
      controller.setDifficulty(GameDifficulty.hard);
      controller.setSeedText('-99');
      expect(controller.goToReview(), isTrue);

      final state = controller.startGame();
      expect(state, isNotNull);
      expect(state!.seed, -99);
      expect(state.difficulty, GameDifficulty.hard);
      expect(state.players.map((player) => player.displayName), [
        'Alice',
        'Bob',
      ]);
      expect(controller.startError, isNull);
    });

    test('invalid draft refused by goToReview notifies so errors can show', () {
      final controller = NewGameController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.setSeedText('not-a-seed');
      expect(controller.goToReview(), isFalse);
      expect(controller.isReviewing, isFalse);
      expect(notifications, greaterThanOrEqualTo(2));
    });
  });
}
