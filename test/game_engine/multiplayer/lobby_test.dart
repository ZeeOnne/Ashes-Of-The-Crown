import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

LobbyPlayer lobbyPlayer(String id, FactionId? faction, {bool ready = false}) =>
    LobbyPlayer(
      playerId: id,
      displayName: 'Player $id',
      factionId: faction,
      ready: ready,
    );

LobbySettings lobbySettings({
  int maxPlayers = 8,
  GameDifficulty difficulty = GameDifficulty.medium,
  int seed = 2026,
}) => LobbySettings(maxPlayers: maxPlayers, difficulty: difficulty, seed: seed);

LobbyState waitingLobby({
  String lobbyId = 'lobby-1',
  String hostId = 'host',
  int maxPlayers = 8,
  int seed = 2026,
  List<LobbyPlayer> players = const [],
}) => LobbyState(
  lobbyId: lobbyId,
  hostId: hostId,
  status: LobbyStatus.waiting,
  settings: lobbySettings(maxPlayers: maxPlayers, seed: seed),
  players: List.unmodifiable(players),
);

Matcher throwsLobbyError(LobbyError error) {
  return throwsA(isA<LobbyException>().having((e) => e.error, 'error', error));
}

void main() {
  group('Lobby — creation', () {
    test('creates a waiting lobby with the creator as host', () {
      final state = Lobby.create(
        LobbyCreationConfig(
          lobbyId: 'lobby-1',
          hostId: 'alice',
          hostDisplayName: 'Alice',
          maxPlayers: 4,
          difficulty: GameDifficulty.easy,
          seed: 7,
        ),
      );

      expect(state.lobbyId, 'lobby-1');
      expect(state.hostId, 'alice');
      expect(state.status, LobbyStatus.waiting);
      expect(state.playerCount, 1);
      expect(state.playerById('alice')?.displayName, 'Alice');
      expect(state.playerById('alice')?.factionId, isNull);
      expect(state.playerById('alice')?.ready, isFalse);
      expect(state.isHost('alice'), isTrue);
    });

    test('host occupies a normal player slot', () {
      final state = Lobby.create(
        LobbyCreationConfig(
          lobbyId: 'lobby-2',
          hostId: 'alice',
          hostDisplayName: 'Alice',
          maxPlayers: 2,
          difficulty: GameDifficulty.medium,
          seed: 1,
        ),
      );
      expect(state.playerCount, 1);
      expect(state.settings.maxPlayers, 2);
    });

    test('supports optional host faction at creation', () {
      final state = Lobby.create(
        LobbyCreationConfig(
          lobbyId: 'lobby-3',
          hostId: 'alice',
          hostDisplayName: 'Alice',
          hostFactionId: FactionId.houseValtherion,
          maxPlayers: 8,
          difficulty: GameDifficulty.medium,
          seed: 1,
        ),
      );
      expect(state.playerById('alice')?.factionId, FactionId.houseValtherion);
    });

    test('rejects empty lobby id', () {
      expect(
        () => Lobby.create(
          LobbyCreationConfig(
            lobbyId: '',
            hostId: 'alice',
            hostDisplayName: 'Alice',
            maxPlayers: 4,
            difficulty: GameDifficulty.medium,
            seed: 1,
          ),
        ),
        throwsLobbyError(LobbyError.invalidPlayerProfile),
      );
    });

    test('rejects empty host id', () {
      expect(
        () => Lobby.create(
          LobbyCreationConfig(
            lobbyId: 'lobby',
            hostId: '',
            hostDisplayName: 'Alice',
            maxPlayers: 4,
            difficulty: GameDifficulty.medium,
            seed: 1,
          ),
        ),
        throwsLobbyError(LobbyError.invalidPlayerProfile),
      );
    });

    test('rejects empty host display name', () {
      expect(
        () => Lobby.create(
          LobbyCreationConfig(
            lobbyId: 'lobby',
            hostId: 'alice',
            hostDisplayName: '',
            maxPlayers: 4,
            difficulty: GameDifficulty.medium,
            seed: 1,
          ),
        ),
        throwsLobbyError(LobbyError.invalidPlayerProfile),
      );
    });

    test('rejects maxPlayers below 2', () {
      expect(
        () => Lobby.create(
          LobbyCreationConfig(
            lobbyId: 'lobby',
            hostId: 'alice',
            hostDisplayName: 'Alice',
            maxPlayers: 1,
            difficulty: GameDifficulty.medium,
            seed: 1,
          ),
        ),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
    });

    test('rejects maxPlayers above 8', () {
      expect(
        () => Lobby.create(
          LobbyCreationConfig(
            lobbyId: 'lobby',
            hostId: 'alice',
            hostDisplayName: 'Alice',
            maxPlayers: 9,
            difficulty: GameDifficulty.medium,
            seed: 1,
          ),
        ),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
    });
  });

  group('Lobby — add player', () {
    test('adds players up to the configured maximum', () {
      var state = waitingLobby(
        maxPlayers: 4,
        players: [lobbyPlayer('a', FactionId.houseValtherion)],
      );
      for (final id in ['b', 'c', 'd']) {
        state = Lobby.addPlayer(state, id, 'Player $id');
      }
      expect(state.playerCount, 4);
      expect(state.status, LobbyStatus.waiting);
    });

    test('rejects a ninth player when max is 8', () {
      final players = [
        for (var i = 0; i < 8; i++) lobbyPlayer('p$i', FactionId.values[i]),
      ];
      final state = waitingLobby(maxPlayers: 8, players: players);
      expect(
        () => Lobby.addPlayer(state, 'p9', 'Player 9'),
        throwsLobbyError(LobbyError.lobbyFull),
      );
    });

    test('rejects duplicate player ids', () {
      final state = waitingLobby(
        players: [lobbyPlayer('same', FactionId.houseValtherion)],
      );
      expect(
        () => Lobby.addPlayer(state, 'same', 'Other'),
        throwsLobbyError(LobbyError.duplicatePlayerId),
      );
    });

    test('rejects empty player id', () {
      final state = waitingLobby();
      expect(
        () => Lobby.addPlayer(state, '', 'Nope'),
        throwsLobbyError(LobbyError.invalidPlayerProfile),
      );
    });

    test('rejects empty display name', () {
      final state = waitingLobby();
      expect(
        () => Lobby.addPlayer(state, 'bob', ''),
        throwsLobbyError(LobbyError.invalidPlayerProfile),
      );
    });

    test('rejects adding to a started lobby', () {
      final state = waitingLobby().copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.addPlayer(state, 'new', 'New'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('rejects adding to a closed lobby', () {
      final state = waitingLobby().copyWith(status: LobbyStatus.closed);
      expect(
        () => Lobby.addPlayer(state, 'new', 'New'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('adding a player does not mutate the original state', () {
      final state = waitingLobby(
        players: [lobbyPlayer('a', FactionId.houseValtherion)],
      );
      final originalCount = state.playerCount;
      try {
        Lobby.addPlayer(state, 'b', 'Bob');
      } on LobbyException {
        // Expected; original state must be untouched.
      }
      expect(state.playerCount, originalCount);
    });
  });

  group('Lobby — remove player', () {
    test('removes a non-host player', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      );
      final result = Lobby.removePlayer(state, 'host', 'bob');
      expect(result.playerCount, 1);
      expect(result.playerById('bob'), isNull);
      expect(result.hostId, 'host');
    });

    test('transfers host when the host leaves and players remain', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
          lobbyPlayer('carol', FactionId.houseElarion),
        ],
      );
      final result = Lobby.removePlayer(state, 'host', 'host');
      expect(result.hostId, 'bob');
      expect(result.playerCount, 2);
      expect(result.playerById('host'), isNull);
    });

    test('closes the lobby when the last player (the host) leaves', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion)],
      );
      final result = Lobby.removePlayer(state, 'host', 'host');
      expect(result.status, LobbyStatus.closed);
      expect(result.playerCount, 0);
    });

    test('rejects removal by a non-host', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      );
      expect(
        () => Lobby.removePlayer(state, 'bob', 'host'),
        throwsLobbyError(LobbyError.notHost),
      );
    });

    test('rejects removing an unknown player', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion)],
      );
      expect(
        () => Lobby.removePlayer(state, 'host', 'ghost'),
        throwsLobbyError(LobbyError.playerNotFound),
      );
    });

    test('rejects removal from a started lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      ).copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.removePlayer(state, 'host', 'bob'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });
  });

  group('Lobby — assign faction', () {
    test('assigns a faction to a player', () {
      final state = waitingLobby(players: [lobbyPlayer('alice', null)]);
      final result = Lobby.assignFaction(
        state,
        'alice',
        FactionId.houseValtherion,
      );
      expect(result.playerById('alice')?.factionId, FactionId.houseValtherion);
      expect(result.status, LobbyStatus.waiting);
    });

    test('reassigns a faction to a different faction', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion)],
      );
      final result = Lobby.assignFaction(
        state,
        'alice',
        FactionId.houseDravenhold,
      );
      expect(result.playerById('alice')?.factionId, FactionId.houseDravenhold);
    });

    test('rejects duplicate factions', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('alice', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      );
      expect(
        () => Lobby.assignFaction(state, 'bob', FactionId.houseValtherion),
        throwsLobbyError(LobbyError.duplicateFaction),
      );
    });

    test('allows re-selecting the same faction', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion)],
      );
      final result = Lobby.assignFaction(
        state,
        'alice',
        FactionId.houseValtherion,
      );
      expect(result.playerById('alice')?.factionId, FactionId.houseValtherion);
    });

    test('rejects assigning to an unknown player', () {
      final state = waitingLobby(players: [lobbyPlayer('alice', null)]);
      expect(
        () => Lobby.assignFaction(state, 'ghost', FactionId.houseValtherion),
        throwsLobbyError(LobbyError.playerNotFound),
      );
    });

    test('rejects faction assignment in a started lobby', () {
      final state = waitingLobby(players: [lobbyPlayer('alice', null)])
          .copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.assignFaction(state, 'alice', FactionId.houseValtherion),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('a player cannot modify another player\u2019s faction', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('alice', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      );
      // Bob's operation targets bob's own faction only; alice is untouched.
      final result = Lobby.assignFaction(state, 'bob', FactionId.houseElarion);
      expect(result.playerById('alice')?.factionId, FactionId.houseValtherion);
      expect(result.playerById('bob')?.factionId, FactionId.houseElarion);
    });
  });

  group('Lobby — readiness', () {
    test('sets a player\u2019s own readiness', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion)],
      );
      final result = Lobby.setReady(state, 'alice', true);
      expect(result.playerById('alice')?.ready, isTrue);
    });

    test('unsets readiness', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion, ready: true)],
      );
      final result = Lobby.setReady(state, 'alice', false);
      expect(result.playerById('alice')?.ready, isFalse);
      expect(result.status, LobbyStatus.waiting);
    });

    test('rejects readiness changes for an unknown player', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion)],
      );
      expect(
        () => Lobby.setReady(state, 'ghost', true),
        throwsLobbyError(LobbyError.playerNotFound),
      );
    });

    test('rejects readiness changes in a started lobby', () {
      final state = waitingLobby(
        players: [lobbyPlayer('alice', FactionId.houseValtherion)],
      ).copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.setReady(state, 'alice', false),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('a player cannot modify another player\u2019s readiness', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('alice', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      );
      final result = Lobby.setReady(state, 'bob', false);
      expect(result.playerById('alice')?.ready, isFalse);
      expect(result.playerById('bob')?.ready, isFalse);
    });

    test(
      'transitions to readyToStart when all players are ready with factions',
      () {
        final state = waitingLobby(
          players: [
            lobbyPlayer('alice', FactionId.houseValtherion),
            lobbyPlayer('bob', FactionId.houseDravenhold),
          ],
        );
        final step1 = Lobby.setReady(state, 'alice', true);
        expect(step1.status, LobbyStatus.waiting);
        final step2 = Lobby.setReady(step1, 'bob', true);
        expect(step2.status, LobbyStatus.readyToStart);
      },
    );

    test('transitions back to waiting when a player un-readies', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('alice', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.setReady(state, 'bob', false);
      expect(result.status, LobbyStatus.waiting);
    });
  });

  group('Lobby — update settings', () {
    test('allows the host to update settings', () {
      final state = waitingLobby(maxPlayers: 8);
      final updated = lobbySettings(maxPlayers: 4, seed: 99);
      final result = Lobby.updateSettings(state, 'host', updated);
      expect(result.settings.maxPlayers, 4);
      expect(result.settings.seed, 99);
      expect(result.hostId, 'host');
    });

    test('rejects settings updates by a non-host', () {
      final state = waitingLobby();
      expect(
        () =>
            Lobby.updateSettings(state, 'guest', lobbySettings(maxPlayers: 4)),
        throwsLobbyError(LobbyError.notHost),
      );
    });

    test('rejects settings updates in a started lobby', () {
      final state = waitingLobby().copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.updateSettings(state, 'host', lobbySettings(maxPlayers: 4)),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('rejects maxPlayers below the current player count', () {
      final state = waitingLobby(
        maxPlayers: 8,
        players: [
          lobbyPlayer('host', FactionId.houseValtherion),
          lobbyPlayer('bob', FactionId.houseDravenhold),
        ],
      );
      expect(
        () => Lobby.updateSettings(state, 'host', lobbySettings(maxPlayers: 1)),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
    });
  });

  group('Lobby — start authorization', () {
    test('allows the host to start a ready lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.start(state, 'host');
      expect(result.lobbyState.status, LobbyStatus.started);
      expect(result.configuration.seed, 2026);
      expect(result.configuration.difficulty, GameDifficulty.medium);
      expect(result.configuration.playerCount, 2);
    });

    test('rejects start by a non-host', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.readyToStart);
      expect(
        () => Lobby.start(state, 'bob'),
        throwsLobbyError(LobbyError.notHost),
      );
    });

    test('rejects start when fewer than two players', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion, ready: true)],
      );
      expect(
        () => Lobby.start(state, 'host'),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
    });

    test('rejects start when a player has no faction', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', null, ready: true),
        ],
      );
      expect(
        () => Lobby.start(state, 'host'),
        throwsLobbyError(LobbyError.missingFaction),
      );
    });

    test('rejects start when a player is not ready', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: false),
        ],
      );
      expect(
        () => Lobby.start(state, 'host'),
        throwsLobbyError(LobbyError.playerNotReady),
      );
    });

    test('rejects start on an already started lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.start(state, 'host'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('rejects start on a closed lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.closed);
      expect(
        () => Lobby.start(state, 'host'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });
  });

  group('Lobby — close', () {
    test('allows the host to close a waiting lobby', () {
      final state = waitingLobby();
      final result = Lobby.close(state, 'host');
      expect(result.status, LobbyStatus.closed);
    });

    test('allows the host to close a readyToStart lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.close(state, 'host');
      expect(result.status, LobbyStatus.closed);
    });

    test('rejects close by a non-host', () {
      final state = waitingLobby();
      expect(
        () => Lobby.close(state, 'guest'),
        throwsLobbyError(LobbyError.notHost),
      );
    });

    test('rejects closing a started lobby', () {
      final state = waitingLobby().copyWith(status: LobbyStatus.started);
      expect(
        () => Lobby.close(state, 'host'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });

    test('rejects closing an already closed lobby', () {
      final state = waitingLobby().copyWith(status: LobbyStatus.closed);
      expect(
        () => Lobby.close(state, 'host'),
        throwsLobbyError(LobbyError.lobbyStartedOrClosed),
      );
    });
  });

  group('Lobby — invalid operations preserve original state', () {
    test('add player failure leaves state unchanged', () {
      final state = waitingLobby(
        maxPlayers: 2,
        players: [
          lobbyPlayer('a', FactionId.houseValtherion),
          lobbyPlayer('b', FactionId.houseDravenhold),
        ],
      );
      try {
        Lobby.addPlayer(state, 'c', 'C');
      } on LobbyException {
        // Expected; original state must be untouched.
      }
      expect(state.playerCount, 2);
      expect(state.playerById('c'), isNull);
    });

    test('duplicate faction failure leaves state unchanged', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('a', FactionId.houseValtherion),
          lobbyPlayer('b', FactionId.houseDravenhold),
        ],
      );
      try {
        Lobby.assignFaction(state, 'b', FactionId.houseValtherion);
      } on LobbyException {
        // Expected; original state must be untouched.
      }
      expect(state.playerById('b')?.factionId, FactionId.houseDravenhold);
    });

    test('non-host start failure leaves state unchanged', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('host', FactionId.houseValtherion, ready: true),
          lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
        ],
      ).copyWith(status: LobbyStatus.readyToStart);
      try {
        Lobby.start(state, 'bob');
      } on LobbyException {
        // Expected; original state must be untouched.
      }
      expect(state.status, LobbyStatus.readyToStart);
    });
  });

  group('Lobby — validation result', () {
    test('reports valid for a well-formed lobby', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('a', FactionId.houseValtherion),
          lobbyPlayer('b', FactionId.houseDravenhold),
        ],
      );
      final result = Lobby.validate(state);
      expect(result.isValid, isTrue);
      expect(result.errors, isEmpty);
    });

    test('reports duplicate player id without throwing', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('same', FactionId.houseValtherion),
          lobbyPlayer('same', FactionId.houseDravenhold),
        ],
      );
      final result = Lobby.validate(state);
      expect(result.isValid, isFalse);
      expect(
        result.errors.any((e) => e.error == LobbyError.duplicatePlayerId),
        isTrue,
      );
    });

    test('reports duplicate faction without throwing', () {
      final state = waitingLobby(
        players: [
          lobbyPlayer('a', FactionId.houseValtherion),
          lobbyPlayer('b', FactionId.houseValtherion),
        ],
      );
      final result = Lobby.validate(state);
      expect(result.isValid, isFalse);
      expect(
        result.errors.any((e) => e.error == LobbyError.duplicateFaction),
        isTrue,
      );
    });
  });

  group('Lobby — GameInitializer integration', () {
    test('builds a valid GameConfiguration for 2 through 8 players', () {
      for (var count = 2; count <= 8; count++) {
        final players = [
          for (var i = 0; i < count; i++)
            lobbyPlayer('p$i', FactionId.values[i], ready: true),
        ];
        final state = waitingLobby(
          hostId: 'p0',
          maxPlayers: count,
          players: players,
        ).copyWith(status: LobbyStatus.readyToStart);
        final result = Lobby.start(state, 'p0');
        final gameState = GameInitializer.initialize(result.configuration);
        expect(gameState.playerCount, count);
        expect(gameState.seed, result.configuration.seed);
        expect(gameState.difficulty, result.configuration.difficulty);
      }
    });

    test('successful initialization through existing GameInitializer', () {
      final players = [
        lobbyPlayer('alice', FactionId.houseValtherion, ready: true),
        lobbyPlayer('bob', FactionId.houseDravenhold, ready: true),
      ];
      final state = waitingLobby(
        hostId: 'alice',
        players: players,
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.start(state, 'alice');
      final gameState = GameInitializer.initialize(result.configuration);

      expect(gameState.playerCount, 2);
      expect(gameState.players.map((p) => p.id), ['alice', 'bob']);
      expect(gameState.players.map((p) => p.factionId), [
        FactionId.houseValtherion,
        FactionId.houseDravenhold,
      ]);
      expect(gameState.seed, 2026);
      expect(gameState.difficulty, GameDifficulty.medium);
    });

    test('preserves seeded world generation and difficulty', () {
      final players = [
        lobbyPlayer('a', FactionId.houseValtherion, ready: true),
        lobbyPlayer('b', FactionId.houseDravenhold, ready: true),
      ];
      final state = waitingLobby(
        hostId: 'a',
        maxPlayers: 8,
        seed: 555,
        players: players,
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.start(state, 'a');
      expect(result.configuration.seed, 555);
      final gameState = GameInitializer.initialize(result.configuration);
      expect(gameState.seed, 555);
      expect(gameState.difficulty, GameDifficulty.medium);
    });

    test('unique faction assignments are preserved', () {
      final players = [
        for (final faction in FactionId.values)
          lobbyPlayer('p-${faction.name}', faction, ready: true),
      ];
      final state = waitingLobby(
        hostId: 'p-houseValtherion',
        maxPlayers: 8,
        players: players,
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.start(state, 'p-houseValtherion');
      final gameState = GameInitializer.initialize(result.configuration);
      expect(gameState.playerCount, 8);
      expect(
        gameState.players.map((p) => p.factionId).toSet(),
        FactionId.values.toSet(),
      );
    });
  });

  group('Lobby — equal starting economy', () {
    test('every player starts with identical economic value through GameInitializer', () {
      final players = [
        for (final faction in FactionId.values)
          lobbyPlayer('p-${faction.name}', faction, ready: true),
      ];
      final state = waitingLobby(
        hostId: 'p-houseValtherion',
        maxPlayers: 8,
        players: players,
      ).copyWith(status: LobbyStatus.readyToStart);
      final result = Lobby.start(state, 'p-houseValtherion');
      final gameState = GameInitializer.initialize(result.configuration);

      final baseline = StartingEconomy.standard;
      expect(baseline.totalEconomicValue, 560);

      final values = <int>{};
      for (final player in gameState.players) {
        expect(player.resources, baseline);
        expect(player.treasury, baseline.crown);
        values.add(player.resources.totalEconomicValue);
      }
      expect(values, {baseline.totalEconomicValue});
    });

    test('equal economy across difficulty and seed', () {
      for (final difficulty in GameDifficulty.values) {
        for (final seed in [0, 1, 42, -7, 99991]) {
          final configuration = GameConfiguration(
            seed: seed,
            difficulty: difficulty,
            players: [
              PlayerProfile(
                id: 'a',
                displayName: 'Player a',
                factionId: FactionId.houseValtherion,
              ),
              PlayerProfile(
                id: 'b',
                displayName: 'Player b',
                factionId: FactionId.houseDravenhold,
              ),
            ],
          );
          final gameState = GameInitializer.initialize(configuration);
          for (final player in gameState.players) {
            expect(player.resources, StartingEconomy.standard);
            expect(player.resources.totalEconomicValue, 560);
          }
        }
      }
    });
  });

  group('Lobby — settings bounds and seed validation', () {
    test('create accepts the minimum and maximum accepted seeds', () {
      for (final seed in [
        SeedGenerator.minAcceptedSeed,
        0,
        SeedGenerator.maxAcceptedSeed,
      ]) {
        final state = Lobby.create(
          LobbyCreationConfig(
            lobbyId: 'lobby-seed',
            hostId: 'host',
            hostDisplayName: 'Host',
            maxPlayers: 2,
            difficulty: GameDifficulty.medium,
            seed: seed,
          ),
        );
        expect(state.settings.seed, seed);
      }
    });

    test('create rejects seeds outside the accepted range', () {
      for (final seed in [
        SeedGenerator.minAcceptedSeed - 1,
        SeedGenerator.maxAcceptedSeed + 1,
      ]) {
        expect(
          () => Lobby.create(
            LobbyCreationConfig(
              lobbyId: 'lobby-seed',
              hostId: 'host',
              hostDisplayName: 'Host',
              maxPlayers: 2,
              difficulty: GameDifficulty.medium,
              seed: seed,
            ),
          ),
          throwsLobbyError(LobbyError.invalidSettings),
          reason: 'seed $seed',
        );
      }
    });

    test('updateSettings rejects maxPlayers above 8 but keeps the state', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion)],
      );
      expect(
        () => Lobby.updateSettings(
          state,
          'host',
          lobbySettings(maxPlayers: LobbySettings.maxPlayersLimit + 1),
        ),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
      expect(state.settings.maxPlayers, 8);
    });

    test('updateSettings rejects maxPlayers below 2 but keeps the state', () {
      final state = waitingLobby(players: const []);
      expect(
        () => Lobby.updateSettings(
          state,
          'host',
          lobbySettings(maxPlayers: LobbySettings.minPlayers - 1),
        ),
        throwsLobbyError(LobbyError.invalidPlayerCount),
      );
      expect(state.settings.maxPlayers, 8);
    });

    test('updateSettings rejects out-of-range seeds', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion)],
      );
      for (final seed in [
        SeedGenerator.minAcceptedSeed - 1,
        SeedGenerator.maxAcceptedSeed + 1,
      ]) {
        expect(
          () => Lobby.updateSettings(state, 'host', lobbySettings(seed: seed)),
          throwsLobbyError(LobbyError.invalidSettings),
          reason: 'seed $seed',
        );
      }
      expect(state.settings.seed, 2026);
    });

    test('updateSettings accepts a valid capacity and seed', () {
      final state = waitingLobby(
        players: [lobbyPlayer('host', FactionId.houseValtherion)],
      );
      final updated = Lobby.updateSettings(
        state,
        'host',
        lobbySettings(
          maxPlayers: LobbySettings.maxPlayersLimit,
          seed: SeedGenerator.maxAcceptedSeed,
        ),
      );
      expect(updated.settings.maxPlayers, LobbySettings.maxPlayersLimit);
      expect(updated.settings.seed, SeedGenerator.maxAcceptedSeed);
    });
  });
}
