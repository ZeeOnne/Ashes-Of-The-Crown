import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerProfile profile(String id, FactionId faction) =>
    PlayerProfile(id: id, displayName: 'Player $id', factionId: faction);

List<PlayerProfile> playersForCount(int count) => [
  for (var i = 0; i < count; i++) profile('p$i', FactionId.values[i]),
];

GameState initialize({
  int seed = 2026,
  GameDifficulty difficulty = GameDifficulty.medium,
  List<PlayerProfile>? players,
}) {
  return GameInitializer.initialize(
    GameConfiguration(
      seed: seed,
      difficulty: difficulty,
      players: players ?? playersForCount(2),
    ),
  );
}

Matcher throwsSetupError(GameSetupError error) {
  return throwsA(
    isA<GameSetupException>().having((e) => e.error, 'error', error),
  );
}

void main() {
  group('GameInitializer — valid setups', () {
    test('supports every player count from 2 to 8', () {
      for (var count = 2; count <= 8; count++) {
        final players = playersForCount(count);
        final state = initialize(players: players);

        expect(state.playerCount, count);
        expect(state.players.map((player) => player.profile), players);
        expect(state.world.regions, hasLength(8));
        expect(state.regionOwners, hasLength(8));

        final ownedRegions = <RegionId>[];
        for (final player in state.players) {
          final owned = state.regionsOwnedBy(player.id);
          expect(owned, hasLength(1));
          expect(state.ownerOf(owned.single.id), player);
          expect(state.ownerIdOf(owned.single.id), player.id);
          ownedRegions.add(owned.single.id);
        }
        expect(ownedRegions.toSet(), hasLength(count));
        expect(state.unclaimedRegions, hasLength(8 - count));
        for (final region in state.unclaimedRegions) {
          expect(state.ownerOf(region.id), isNull);
          expect(state.ownerIdOf(region.id), isNull);
        }
      }
    });

    test('supports all eight factions together', () {
      final players = [
        for (final faction in FactionId.values)
          profile('player-${faction.name}', faction),
      ];
      final state = initialize(players: players);

      expect(state.playerCount, 8);
      expect(
        state.players.map((player) => player.factionId).toSet(),
        FactionId.values.toSet(),
      );
      expect(state.unclaimedRegions, isEmpty);
      for (final player in state.players) {
        expect(player.faction, FactionCatalog.byId(player.factionId));
        expect(player.faction.name, isNotEmpty);
      }
    });

    test('supports Easy, Medium, and Hard difficulties', () {
      for (final difficulty in GameDifficulty.values) {
        final state = initialize(difficulty: difficulty);

        expect(state.difficulty, difficulty);
        expect(difficulty.displayName, isNotEmpty);
        expect(difficulty.description, isNotEmpty);
      }
      expect(GameDifficulty.values.map((d) => d.displayName), [
        'Easy',
        'Medium',
        'Hard',
      ]);
    });

    test('allocates the standard starting treasury and resources', () {
      final state = initialize(players: playersForCount(8));

      for (final player in state.players) {
        expect(player.resources, StartingEconomy.standard);
        expect(player.resources.crown, StartingEconomy.treasuryCrowns);
        expect(player.treasury, StartingEconomy.treasuryCrowns);
        expect(player.resources.totalEconomicValue, 560);
      }
    });

    test('assigns exactly one unique region per player', () {
      final state = initialize(seed: 77, players: playersForCount(5));

      final claimed = state.regionOwners.values
          .where((ownerId) => ownerId != null)
          .toList();
      expect(claimed, hasLength(5));
      expect(claimed.toSet(), hasLength(5));
      expect(claimed.toSet(), state.players.map((player) => player.id).toSet());
      expect(state.regionsOwnedBy('unknown'), isEmpty);
      expect(state.playerById('unknown'), isNull);
    });

    test('player order is preserved as turn order', () {
      final players = playersForCount(4).reversed.toList();
      final state = initialize(players: players);

      expect(state.players.map((player) => player.id), [
        'p3',
        'p2',
        'p1',
        'p0',
      ]);
    });

    test('same configuration produces identical state', () {
      final first = initialize(seed: 314159, players: playersForCount(6));
      final second = initialize(seed: 314159, players: playersForCount(6));

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first.regionOwners, second.regionOwners);
      expect(first.world, second.world);
    });

    test('seed determines ownership, with differences across seeds', () {
      final ownerships = <String>{};
      for (var seed = 0; seed < 20; seed++) {
        final state = initialize(seed: seed, players: playersForCount(2));
        final ownedByP0 = state.regionsOwnedBy('p0').single.id;
        final ownedByP1 = state.regionsOwnedBy('p1').single.id;
        expect(ownedByP0, isNot(ownedByP1));
        ownerships.add('${ownedByP0.name}:${ownedByP1.name}');
      }
      expect(ownerships.length, greaterThan(1));
    });

    test(
      'world depends only on the seed, not on player count or difficulty',
      () {
        final twoPlayersEasy = initialize(
          seed: 555,
          difficulty: GameDifficulty.easy,
          players: playersForCount(2),
        );
        final eightPlayersHard = initialize(
          seed: 555,
          difficulty: GameDifficulty.hard,
          players: playersForCount(8),
        );

        expect(twoPlayersEasy.world, eightPlayersHard.world);
        expect(twoPlayersEasy.world, WorldGenerator.generate(555));
        // Same seed and player list gives the same ownership regardless of
        // difficulty.
        final easySix = initialize(
          seed: 555,
          difficulty: GameDifficulty.easy,
          players: playersForCount(6),
        );
        final hardSix = initialize(
          seed: 555,
          difficulty: GameDifficulty.hard,
          players: playersForCount(6),
        );
        expect(easySix.regionOwners, hardSix.regionOwners);
      },
    );
  });

  group('GameInitializer — validation', () {
    test('rejects player counts outside 2-8', () {
      for (final count in [0, 1, 9, 12]) {
        final players = [
          for (var i = 0; i < count; i++)
            profile('p$i', FactionId.values[i % FactionId.values.length]),
        ];
        expect(
          () => initialize(players: players),
          throwsSetupError(GameSetupError.invalidPlayerCount),
          reason: 'player count $count must be rejected',
        );
      }
    });

    test('rejects duplicate faction selections', () {
      final players = [
        profile('p1', FactionId.houseValtherion),
        profile('p2', FactionId.houseValtherion),
      ];

      expect(
        () => initialize(players: players),
        throwsSetupError(GameSetupError.duplicateFaction),
      );
    });

    test('rejects duplicate player ids', () {
      final players = [
        profile('same', FactionId.houseValtherion),
        profile('same', FactionId.houseDravenhold),
      ];

      expect(
        () => initialize(players: players),
        throwsSetupError(GameSetupError.duplicatePlayerId),
      );
    });

    test('rejects empty or whitespace-only ids and display names', () {
      expect(
        () => initialize(
          players: [
            const PlayerProfile(
              id: '',
              displayName: 'Alice',
              factionId: FactionId.houseValtherion,
            ),
            profile('p2', FactionId.houseDravenhold),
          ],
        ),
        throwsSetupError(GameSetupError.invalidPlayerProfile),
      );
      expect(
        () => initialize(
          players: [
            const PlayerProfile(
              id: '   ',
              displayName: 'Alice',
              factionId: FactionId.houseValtherion,
            ),
            profile('p2', FactionId.houseDravenhold),
          ],
        ),
        throwsSetupError(GameSetupError.invalidPlayerProfile),
      );
      expect(
        () => initialize(
          players: [
            const PlayerProfile(
              id: 'p1',
              displayName: '   ',
              factionId: FactionId.houseValtherion,
            ),
            profile('p2', FactionId.houseDravenhold),
          ],
        ),
        throwsSetupError(GameSetupError.invalidPlayerProfile),
      );
    });

    test('defaults players to human control and rejects AI for now', () {
      final human = profile('p1', FactionId.houseValtherion);
      expect(human.controller, PlayerController.human);

      expect(
        () => initialize(
          players: const [
            PlayerProfile(
              id: 'p1',
              displayName: 'Alice',
              factionId: FactionId.houseValtherion,
              controller: PlayerController.ai,
            ),
            PlayerProfile(
              id: 'p2',
              displayName: 'Bob',
              factionId: FactionId.houseDravenhold,
            ),
          ],
        ),
        throwsSetupError(GameSetupError.unsupportedPlayerController),
      );
    });

    test('GameSetupValidator reports the same errors directly', () {
      final configuration = GameConfiguration(
        seed: 1,
        difficulty: GameDifficulty.medium,
        players: [profile('solo', FactionId.houseElarion)],
      );
      expect(
        () => GameSetupValidator.validate(configuration),
        throwsSetupError(GameSetupError.invalidPlayerCount),
      );
    });

    test('exception describes its error code', () {
      const exception = GameSetupException(
        GameSetupError.duplicateFaction,
        'duplicate',
      );
      expect(exception.toString(), contains('duplicateFaction'));
      expect(exception.toString(), contains('duplicate'));
    });
  });

  group('Faction fairness', () {
    test('all eight factions start with identical resources and value', () {
      final players = [
        for (final faction in FactionId.values)
          profile('p-${faction.name}', faction),
      ];
      final state = initialize(seed: 2026, players: players);

      final baseline = StartingEconomy.standard;
      expect(baseline.totalEconomicValue, 560);

      for (final player in state.players) {
        expect(
          player.resources,
          baseline,
          reason: '${player.faction.name} must start with the baseline',
        );
        expect(
          player.resources.totalEconomicValue,
          baseline.totalEconomicValue,
        );
        expect(player.treasury, baseline.crown);
      }

      expect(
        state.players
            .map((player) => player.resources.totalEconomicValue)
            .toSet(),
        {560},
      );
      expect(state.players.map((player) => player.resources).toSet(), {
        baseline,
      });
    });

    test('no faction doctrine changes starting resources for any difficulty or seed', () {
      for (final difficulty in GameDifficulty.values) {
        for (final seed in [0, 1, 42, -7, 99991]) {
          for (final faction in FactionId.values) {
            final opponent = FactionId.values.firstWhere(
              (other) => other != faction,
            );
            final state = initialize(
              seed: seed,
              difficulty: difficulty,
              players: [profile('a', faction), profile('b', opponent)],
            );

            for (final player in state.players) {
              expect(
                player.resources,
                StartingEconomy.standard,
                reason:
                    '${player.faction.name} changed resources for '
                    '${difficulty.name} seed $seed',
              );
              expect(
                player.resources.totalEconomicValue,
                StartingEconomy.standard.totalEconomicValue,
              );
            }
          }
        }
      }
    });

    test('starting resources do not depend on the assigned region', () {
      final inventoriesBySeed = <int, Set<int>>{};
      for (var seed = 0; seed < 10; seed++) {
        final state = initialize(seed: seed, players: playersForCount(4));
        inventoriesBySeed[seed] = {
          for (final player in state.players)
            player.resources.totalEconomicValue,
        };
      }

      for (final values in inventoriesBySeed.values) {
        expect(values, {StartingEconomy.standard.totalEconomicValue});
      }
    });
  });
}
