import 'dart:convert';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';
import 'package:flutter_test/flutter_test.dart';

Object? _jsonRoundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json));

LobbyCreationConfig _config({int maxPlayers = 4}) => LobbyCreationConfig(
  lobbyId: 'lan-lobby',
  hostId: 'host',
  hostDisplayName: 'Host',
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: maxPlayers,
  difficulty: GameDifficulty.hard,
  seed: 2026,
);

GameState _gameState() {
  var state = GameInitializer.initialize(
    GameConfiguration(
      seed: 2026,
      difficulty: GameDifficulty.medium,
      players: const [
        PlayerProfile(
          id: 'alice',
          displayName: 'Alice',
          factionId: FactionId.houseValtherion,
        ),
        PlayerProfile(
          id: 'bob',
          displayName: 'Bob',
          factionId: FactionId.houseDravenhold,
        ),
        PlayerProfile(
          id: 'carol',
          displayName: 'Carol',
          factionId: FactionId.houseElarion,
        ),
      ],
    ),
  );
  final aliceSettlement = state.domainOf('alice').settlements.single;
  state = GameCommands.constructBuilding(
    state,
    playerId: 'alice',
    settlementId: aliceSettlement.id,
    type: BuildingType.lumberCamp,
  );
  state = GameCommands.upgradeBuilding(
    state,
    playerId: 'alice',
    settlementId: aliceSettlement.id,
    type: BuildingType.farm,
  );
  state = GameCommands.endTurn(state, playerId: 'alice').state;
  state = GameCommands.endTurn(state, playerId: 'bob').state;
  state = GameCommands.endTurn(state, playerId: 'carol').state;
  return state;
}

void main() {
  group('LobbyCodec', () {
    test('round-trips a fully populated lobby state', () {
      var state = Lobby.create(_config(maxPlayers: 3));
      state = Lobby.addPlayer(state, 'player-1', 'Guest One');
      state = Lobby.addPlayer(state, 'player-2', 'Guest Two');
      state = Lobby.assignFaction(state, 'player-1', FactionId.houseDravenhold);
      state = Lobby.assignFaction(state, 'player-2', FactionId.houseElarion);
      state = Lobby.setReady(state, 'host', true);
      state = Lobby.setReady(state, 'player-1', true);
      state = Lobby.setReady(state, 'player-2', true);
      expect(state.status, LobbyStatus.readyToStart);

      final decoded = LobbyCodec.fromJson(
        _jsonRoundTrip(LobbyCodec.toJson(state)),
      );

      expect(decoded, state);
      expect(decoded.status, LobbyStatus.readyToStart);
      expect(decoded.settings.difficulty, GameDifficulty.hard);
      expect(decoded.playerById('player-2')!.factionId, FactionId.houseElarion);
      expect(decoded.playerById('player-1')!.ready, isTrue);
    });

    test('rejects malformed lobby snapshots', () {
      expect(
        () => LobbyCodec.fromJson('not-a-lobby'),
        throwsA(isA<FormatException>()),
      );

      final valid = LobbyCodec.toJson(Lobby.create(_config()));
      final unknownStatus = Map<String, Object?>.from(valid)
        ..['status'] = 'teleporting';
      expect(
        () => LobbyCodec.fromJson(unknownStatus),
        throwsA(isA<FormatException>()),
      );

      final duplicatePlayers = Map<String, Object?>.from(valid)
        ..['players'] = [
          <String, Object?>{
            'playerId': 'host',
            'displayName': 'Host',
            'ready': false,
          },
          <String, Object?>{
            'playerId': 'host',
            'displayName': 'Impostor',
            'ready': false,
          },
        ];
      expect(
        () => LobbyCodec.fromJson(duplicatePlayers),
        throwsA(isA<FormatException>()),
      );

      final badSettings = Map<String, Object?>.from(valid)
        ..['settings'] = <String, Object?>{
          'maxPlayers': 'many',
          'difficulty': 'hard',
          'seed': 1,
        };
      expect(
        () => LobbyCodec.fromJson(badSettings),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('GameStateCodec', () {
    test('round-trips the complete game state after commands', () {
      final state = _gameState();
      expect(state.round, 2);

      final decoded = GameStateCodec.fromJson(
        _jsonRoundTrip(GameStateCodec.toJson(state)),
      );

      expect(decoded, state);
      expect(decoded.round, state.round);
      expect(decoded.activePlayerId, state.activePlayerId);
      expect(decoded.activePlayer.resources, state.activePlayer.resources);
      for (final player in state.players) {
        expect(decoded.playerById(player.id), player);
      }
      expect(decoded.domainOf('alice'), state.domainOf('alice'));
      for (final regionId in RegionId.values) {
        expect(
          decoded.world.regionById(regionId),
          state.world.regionById(regionId),
        );
        expect(decoded.territoryOf(regionId), state.territoryOf(regionId));
      }
    });

    test('rejects malformed game snapshots', () {
      final valid = GameStateCodec.toJson(_gameState());

      expect(
        () => GameStateCodec.fromJson(<Object?>[]),
        throwsA(isA<FormatException>()),
      );

      final unknownRegion = Map<String, Object?>.from(valid);
      final world = Map<String, Object?>.from(
        valid['world'] as Map<String, Object?>,
      );
      world['regions'] = 'not-a-list';
      unknownRegion['world'] = world;
      expect(
        () => GameStateCodec.fromJson(unknownRegion),
        throwsA(isA<FormatException>()),
      );

      final badPlayers = Map<String, Object?>.from(valid)..['players'] = [];
      expect(
        () => GameStateCodec.fromJson(badPlayers),
        throwsA(isA<FormatException>()),
      );

      final badResources =
          jsonDecode(jsonEncode(valid)) as Map<String, Object?>;
      final players = (badResources['players'] as List<Object?>);
      final first = Map<String, Object?>.from(
        players.first as Map<String, Object?>,
      );
      final resources = Map<String, Object?>.from(
        first['resources'] as Map<String, Object?>,
      );
      resources['crown'] = 'lots';
      first['resources'] = resources;
      players[0] = first;
      expect(
        () => GameStateCodec.fromJson(badResources),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
