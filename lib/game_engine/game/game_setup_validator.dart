import '../factions/faction.dart';
import '../factions/faction_catalog.dart';
import 'game_configuration.dart';
import 'game_setup_exception.dart';
import 'player_profile.dart';

/// Validates a [GameConfiguration] before any game state is created.
class GameSetupValidator {
  const GameSetupValidator._();

  /// Throws [GameSetupException] if [configuration] is not a legal setup.
  ///
  /// Rules:
  /// - the player count must be between [GameConfiguration.minPlayers] and
  ///   [GameConfiguration.maxPlayers] inclusive (2–8);
  /// - every player id and display name must be non-empty after trimming;
  /// - only [PlayerController.human] players are supported for now;
  /// - player ids must be unique;
  /// - no two players may select the same faction.
  static void validate(GameConfiguration configuration) {
    final players = configuration.players;
    final count = players.length;
    if (count < GameConfiguration.minPlayers ||
        count > GameConfiguration.maxPlayers) {
      throw GameSetupException(
        GameSetupError.invalidPlayerCount,
        'A game needs between ${GameConfiguration.minPlayers} and '
        '${GameConfiguration.maxPlayers} players; received $count.',
      );
    }

    final playerIds = <String>{};
    final factions = <FactionId>{};
    for (var i = 0; i < players.length; i++) {
      final player = players[i];
      if (player.id.trim().isEmpty) {
        throw GameSetupException(
          GameSetupError.invalidPlayerProfile,
          'Player at index $i has an empty id.',
        );
      }
      if (player.displayName.trim().isEmpty) {
        throw GameSetupException(
          GameSetupError.invalidPlayerProfile,
          'Player "${player.id}" has an empty display name.',
        );
      }
      if (player.controller != PlayerController.human) {
        throw GameSetupException(
          GameSetupError.unsupportedPlayerController,
          'Player "${player.id}" uses an unsupported controller '
          '(${player.controller.name}); only local human players are '
          'available in this milestone.',
        );
      }
      if (!playerIds.add(player.id)) {
        throw GameSetupException(
          GameSetupError.duplicatePlayerId,
          'Player id "${player.id}" is used more than once.',
        );
      }
      if (!factions.add(player.factionId)) {
        throw GameSetupException(
          GameSetupError.duplicateFaction,
          '${FactionCatalog.byId(player.factionId).name} was selected by more '
          'than one player.',
        );
      }
    }
  }
}
