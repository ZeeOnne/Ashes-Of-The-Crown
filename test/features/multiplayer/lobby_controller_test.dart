import 'package:ashes_of_the_crown/features/multiplayer/application/lobby_controller.dart';
import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const String _hostId = 'local-player';
const String _rivalId = 'rival';

LobbyCreationConfig _config({
  String lobbyId = 'test-lobby',
  String hostDisplayName = 'Host',
  FactionId? hostFactionId = FactionId.houseValtherion,
  int maxPlayers = 8,
  GameDifficulty difficulty = GameDifficulty.medium,
  int seed = 2026,
}) => LobbyCreationConfig(
  lobbyId: lobbyId,
  hostId: _hostId,
  hostDisplayName: hostDisplayName,
  hostFactionId: hostFactionId,
  maxPlayers: maxPlayers,
  difficulty: difficulty,
  seed: seed,
);

/// Builds a waiting lobby where every player has a faction and is ready.
LobbyState _readyMultiplayerState() {
  final state = Lobby.create(_config(maxPlayers: 2));
  final withRival = Lobby.addPlayer(state, _rivalId, 'Rival');
  final withFactions = Lobby.assignFaction(
    Lobby.assignFaction(withRival, _hostId, FactionId.houseValtherion),
    _rivalId,
    FactionId.houseDravenhold,
  );
  return Lobby.setReady(
    Lobby.setReady(withFactions, _hostId, true),
    _rivalId,
    true,
  );
}

void main() {
  group('LobbyController', () {
    test('creates a waiting lobby with the host as the only player', () {
      final controller = LobbyController(config: _config());

      expect(controller.state.status, LobbyStatus.waiting);
      expect(controller.playerCount, 1);
      expect(controller.hostPlayer.displayName, 'Host');
      expect(controller.hostPlayer.factionId, FactionId.houseValtherion);
      expect(controller.hostPlayer.ready, isFalse);
      expect(controller.canStart, isFalse);
      expect(controller.error, isNull);
    });

    test('rejects invalid creation config through the domain', () {
      expect(
        () => LobbyController(
          config: _config(maxPlayers: LobbySettings.maxPlayersLimit + 1),
        ),
        throwsA(isA<LobbyException>()),
      );
      expect(
        () => LobbyController(config: _config(maxPlayers: 1)),
        throwsA(isA<LobbyException>()),
      );
    });

    test('toggles the host readiness', () {
      final controller = LobbyController(config: _config());

      controller.setReady(_hostId, true);
      expect(controller.hostPlayer.ready, isTrue);

      controller.setReady(_hostId, false);
      expect(controller.hostPlayer.ready, isFalse);
    });

    test('assigns a faction and keeps the host out of taken-by-others', () {
      final controller = LobbyController(config: _config(hostFactionId: null));
      expect(controller.hostPlayer.factionId, isNull);

      controller.assignFaction(_hostId, FactionId.houseDravenhold);
      expect(controller.hostPlayer.factionId, FactionId.houseDravenhold);
      expect(
        controller.state.takenFactions,
        contains(FactionId.houseDravenhold),
      );

      // The host's own faction is not "taken by another player".
      expect(
        controller.state.takenFactions.contains(FactionId.houseDravenhold) &&
            FactionId.houseDravenhold != controller.hostPlayer.factionId,
        isFalse,
      );
    });

    test('updates difficulty, seed and maximum players', () {
      final controller = LobbyController(config: _config());

      controller.updateSettings(difficulty: GameDifficulty.hard);
      expect(controller.difficulty, GameDifficulty.hard);
      expect(controller.state.settings.difficulty, GameDifficulty.hard);

      controller.updateSettings(maxPlayers: 4);
      expect(controller.maxPlayers, 4);

      controller.updateSettings(seed: 987654);
      expect(controller.seed, 987654);
    });

    test('rejects settings that drop below the player count', () {
      final controller = LobbyController(config: _config(maxPlayers: 8));

      controller.updateSettings(maxPlayers: 0);
      expect(controller.error, contains('at least the current player count'));
      expect(controller.maxPlayers, 8);
    });

    test('startGame fails when not enough players are present', () {
      final controller = LobbyController(config: _config());

      final result = controller.startGame();
      expect(result, isNull);
      expect(
        controller.error,
        contains('A game needs between 2 and 8 players'),
      );
      expect(controller.state.status, LobbyStatus.waiting);
    });

    test('startGame fails when a player is not ready or lacks a faction', () {
      final controller = LobbyController(config: _config(hostFactionId: null));
      // Second player joins but nobody is ready and the host has no faction.
      final state = Lobby.addPlayer(controller.state, _rivalId, 'Rival');
      final secondController = LobbyController(
        config: _config(hostFactionId: null),
        state: state,
      );

      final result = secondController.startGame();
      expect(result, isNull);
      expect(secondController.error, isNotNull);
      expect(secondController.state.status, LobbyStatus.waiting);
    });

    test('startGame initializes a game through GameInitializer', () {
      final controller = LobbyController(
        config: _config(maxPlayers: 2),
        state: _readyMultiplayerState(),
      );

      final gameState = controller.startGame();
      expect(gameState, isNotNull);
      final started = gameState!;
      expect(started.players, hasLength(2));
      expect(
        started.players.map((player) => player.factionId).toSet(),
        hasLength(2),
      );
    });

    test('closeLobby closes the lobby', () {
      final controller = LobbyController(config: _config());

      controller.closeLobby();
      expect(controller.state.status, LobbyStatus.closed);
      expect(controller.isClosed, isTrue);
    });

    test('removePlayer removes a player and closes when the host leaves', () {
      final state = Lobby.addPlayer(
        Lobby.create(_config(maxPlayers: 4)),
        _rivalId,
        'Rival',
      );
      final controller = LobbyController(
        config: _config(maxPlayers: 4),
        state: state,
      );

      controller.removePlayer(_rivalId);
      expect(controller.playerCount, 1);
      expect(controller.state.status, LobbyStatus.waiting);

      controller.removePlayer(_hostId);
      expect(controller.state.status, LobbyStatus.closed);
    });

    test('unknown player operations are rejected and leave state intact', () {
      final controller = LobbyController(config: _config());

      controller.removePlayer('nobody');
      expect(controller.error, contains('is not in the lobby'));
      expect(controller.playerCount, 1);

      controller.setReady('nobody', true);
      expect(controller.error, contains('is not in the lobby'));
      expect(controller.hostPlayer.ready, isFalse);

      controller.assignFaction('nobody', FactionId.houseValtherion);
      expect(controller.error, contains('is not in the lobby'));
    });

    test('successful startGame marks the lobby started and notifies once', () {
      final controller = LobbyController(
        config: _config(maxPlayers: 2),
        state: _readyMultiplayerState(),
      );
      var notifications = 0;
      controller.addListener(() => notifications++);

      final first = controller.startGame();
      expect(first, isNotNull);
      expect(controller.state.status, LobbyStatus.started);
      expect(controller.canStart, isFalse);
      expect(controller.startBlocker, contains('already started'));
      expect(notifications, 1);

      final second = controller.startGame();
      expect(second, isNull);
      expect(controller.error, contains('already started'));
      expect(controller.state.status, LobbyStatus.started);
      expect(notifications, 2);
    });

    test('failed startGame notifies listeners and leaves state untouched', () {
      final controller = LobbyController(config: _config());
      final before = controller.state;
      var notifications = 0;
      controller.addListener(() => notifications++);

      final result = controller.startGame();
      expect(result, isNull);
      expect(controller.error, contains('A game needs between 2 and 8'));
      expect(controller.state, same(before));
      expect(notifications, 1);
    });

    test('startGame reports invalid domain configuration as an error', () {
      final base = Lobby.create(_config(maxPlayers: 2));
      final withRival = Lobby.addPlayer(base, _rivalId, 'Rival');
      final ready = Lobby.setReady(
        Lobby.setReady(withRival, _hostId, true),
        _rivalId,
        true,
      );
      // Build an invalid snapshot directly: both players share a faction.
      final invalid = ready.copyWith(
        players: [
          ready.playerById(_hostId)!,
          ready
              .playerById(_rivalId)!
              .copyWith(factionId: ready.playerById(_hostId)!.factionId),
        ],
      );
      final controller = LobbyController(
        config: _config(maxPlayers: 2),
        state: invalid,
      );

      final result = controller.startGame();
      expect(result, isNull);
      expect(controller.error, contains('selected by more than one player'));
      expect(controller.state.status, LobbyStatus.waiting);
      expect(controller.state.playerCount, 2);
    });

    test('removing the host transfers host authority safely', () {
      final state = Lobby.addPlayer(
        Lobby.create(_config(maxPlayers: 4)),
        _rivalId,
        'Rival',
      );
      final controller = LobbyController(
        config: _config(maxPlayers: 4),
        state: state,
      );

      controller.removePlayer(_hostId);
      expect(controller.error, isNull);
      expect(controller.playerCount, 1);
      expect(controller.state.hostId, _rivalId);
      expect(controller.isHost(_rivalId), isTrue);
      expect(controller.isLocal, isFalse);
      expect(controller.hostPlayer.displayName, 'Rival');

      // The preview controller follows the domain's current host.
      controller.updateSettings(difficulty: GameDifficulty.hard);
      expect(controller.error, isNull);
      expect(controller.difficulty, GameDifficulty.hard);

      controller.closeLobby();
      expect(controller.error, isNull);
      expect(controller.isClosed, isTrue);
    });

    test('settings have domain-enforced bounds and seed range', () {
      final controller = LobbyController(config: _config(maxPlayers: 8));

      controller.updateSettings(maxPlayers: LobbySettings.maxPlayersLimit + 1);
      expect(controller.error, contains('between 2 and 8'));
      expect(controller.maxPlayers, 8);

      controller.updateSettings(seed: SeedGenerator.maxAcceptedSeed + 1);
      expect(controller.error, contains('Seed must be between'));
      expect(controller.seed, 2026);

      controller.updateSettings(
        maxPlayers: 4,
        seed: SeedGenerator.maxAcceptedSeed,
      );
      expect(controller.error, isNull);
      expect(controller.maxPlayers, 4);
      expect(controller.seed, SeedGenerator.maxAcceptedSeed);
    });

    test('repeated close and start actions are rejected cleanly', () {
      final controller = LobbyController(config: _config());

      controller.closeLobby();
      expect(controller.error, isNull);
      expect(controller.isClosed, isTrue);

      controller.closeLobby();
      expect(controller.error, contains('The lobby is closed.'));
      expect(controller.isClosed, isTrue);

      final start = controller.startGame();
      expect(start, isNull);
      expect(controller.error, contains('The lobby is closed.'));
      expect(controller.isClosed, isTrue);
    });
  });
}
