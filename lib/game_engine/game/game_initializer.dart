import '../random/seeded_random.dart';
import '../resources/starting_economy.dart';
import '../world/region.dart';
import '../world/world_generator.dart';
import 'game_configuration.dart';
import 'game_setup_validator.dart';
import 'game_state.dart';
import 'player_state.dart';
import 'starting_domain.dart';
import 'territory.dart';

/// Creates a validated, deterministic initial [GameState].
class GameInitializer {
  const GameInitializer._();

  /// Salt that separates the ownership shuffle stream from the world
  /// generation stream, so a seed's world is identical for any player count.
  static const int _ownershipSeedSalt = 0x5A17C0DE;

  /// Validates [configuration] and builds the initial game state.
  ///
  /// Steps:
  /// 1. Validate player count, profiles, unique ids, and unique factions.
  /// 2. Generate the world of Aetherion from the configuration's seed.
  /// 3. Shuffle the eight regions with a separate deterministic stream and
  ///    grant the first region to each player in turn order; every remaining
  ///    region stays unclaimed.
  /// 4. Place one identical starting settlement (a level-1 Farm) in each
  ///    player's assigned region. Every player therefore begins with the same
  ///    settlement structure and economic value.
  /// 5. Give every player the same faction-independent starting inventory.
  ///
  /// Throws [GameSetupException] if the configuration is invalid.
  static GameState initialize(GameConfiguration configuration) {
    GameSetupValidator.validate(configuration);

    final world = WorldGenerator.generate(configuration.seed);
    final ownershipRandom = SeededRandom(
      configuration.seed ^ _ownershipSeedSalt,
    );
    final shuffledRegions = ownershipRandom.shuffled(RegionId.values);
    final regionOwners = <RegionId, String?>{
      for (final regionId in RegionId.values) regionId: null,
    };

    final players = <PlayerState>[];
    for (var i = 0; i < configuration.players.length; i++) {
      final profile = configuration.players[i];
      regionOwners[shuffledRegions[i]] = profile.id;
      players.add(
        PlayerState(
          profile: profile,
          resources: StartingEconomy.forNewPlayer(),
        ),
      );
    }

    final territories = <Territory>[];
    for (final regionId in RegionId.values) {
      final ownerId = regionOwners[regionId];
      territories.add(
        Territory(
          regionId: regionId,
          ownerId: ownerId,
          settlements: ownerId == null
              ? const []
              : [
                  StartingDomain.createSettlement(
                    playerId: ownerId,
                    regionId: regionId,
                  ),
                ],
        ),
      );
    }

    return GameState(
      seed: configuration.seed,
      difficulty: configuration.difficulty,
      world: world,
      players: players,
      territories: territories,
    );
  }
}
