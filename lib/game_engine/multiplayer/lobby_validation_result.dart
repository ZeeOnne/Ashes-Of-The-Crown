import '../factions/faction.dart';
import '../factions/faction_catalog.dart';
import 'lobby_error.dart';
import 'lobby_settings.dart';
import 'lobby_state.dart';

/// A single validation problem found while checking a lobby.
class LobbyValidationError {
  const LobbyValidationError(this.error, this.message);

  final LobbyError error;
  final String message;
}

/// The result of validating a lobby state without throwing.
///
/// Use [LobbyValidator.validate] to obtain one. A valid result carries no
/// errors; an invalid result lists every problem found.
class LobbyValidationResult {
  const LobbyValidationResult({required this.isValid, required this.errors});

  /// A valid result with no errors.
  factory LobbyValidationResult.valid() =>
      LobbyValidationResult(isValid: true, errors: const []);

  /// An invalid result with [errors].
  factory LobbyValidationResult.invalid(List<LobbyValidationError> errors) =>
      LobbyValidationResult(isValid: false, errors: List.unmodifiable(errors));

  /// Whether the lobby state is valid.
  final bool isValid;

  /// The validation errors, empty when [isValid] is true.
  final List<LobbyValidationError> errors;
}

/// Non-throwing validation for [LobbyState].
class LobbyValidator {
  const LobbyValidator._();

  /// Validates [state] and returns a [LobbyValidationResult] without throwing.
  static LobbyValidationResult validate(LobbyState state) {
    final errors = <LobbyValidationError>[];

    if (state.playerCount < LobbySettings.minPlayers ||
        state.playerCount > state.settings.maxPlayers) {
      errors.add(
        LobbyValidationError(
          LobbyError.invalidPlayerCount,
          'Player count ${state.playerCount} is outside '
          '${LobbySettings.minPlayers}-${state.settings.maxPlayers}.',
        ),
      );
    }

    final playerIds = <String>{};
    final factions = <FactionId>{};
    for (var i = 0; i < state.players.length; i++) {
      final player = state.players[i];
      if (player.playerId.trim().isEmpty) {
        errors.add(
          LobbyValidationError(
            LobbyError.invalidPlayerProfile,
            'Player at index $i has an empty id.',
          ),
        );
      }
      if (player.displayName.trim().isEmpty) {
        errors.add(
          LobbyValidationError(
            LobbyError.invalidPlayerProfile,
            'Player "${player.playerId}" has an empty display name.',
          ),
        );
      }
      if (!playerIds.add(player.playerId)) {
        errors.add(
          LobbyValidationError(
            LobbyError.duplicatePlayerId,
            'Player id "${player.playerId}" is used more than once.',
          ),
        );
      }
      if (player.factionId != null) {
        if (!factions.add(player.factionId!)) {
          errors.add(
            LobbyValidationError(
              LobbyError.duplicateFaction,
              '${FactionCatalog.byId(player.factionId!).name} was selected by more '
              'than one player.',
            ),
          );
        }
      }
    }

    return errors.isEmpty
        ? LobbyValidationResult.valid()
        : LobbyValidationResult.invalid(errors);
  }
}
