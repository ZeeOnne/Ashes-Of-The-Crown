import 'package:flutter/foundation.dart';

import '../../../core/localization/app_strings.dart';
import '../../../game_engine/game_engine.dart';

/// One player's editable setup row.
@immutable
class PlayerSetupDraft {
  const PlayerSetupDraft({required this.displayName, required this.factionId});

  final String displayName;
  final FactionId factionId;

  PlayerSetupDraft copyWith({String? displayName, FactionId? factionId}) {
    return PlayerSetupDraft(
      displayName: displayName ?? this.displayName,
      factionId: factionId ?? this.factionId,
    );
  }
}

/// Application-level controller for the New Game setup screen.
///
/// Holds the editable draft (difficulty, 2–8 players with unique factions and
/// display names, and world seed text), validates it, and turns it into an
/// initial [GameState] through [GameInitializer]. Widgets render this state
/// and call these methods; they never build engine state themselves.
class NewGameController extends ChangeNotifier {
  NewGameController({int initialSeed = 2026, int Function()? generateSeed})
    : _seedText = '$initialSeed',
      _generateSeed = generateSeed ?? _defaultSeedGenerator;

  static int _defaultSeedGenerator() => SeedGenerator.generate();

  static const int minPlayers = GameConfiguration.minPlayers;
  static const int maxPlayers = GameConfiguration.maxPlayers;
  static const int minSeed = SeedGenerator.minAcceptedSeed;
  static const int maxSeed = SeedGenerator.maxAcceptedSeed;

  static final RegExp _seedPattern = RegExp(r'^-?\d{1,10}$');

  GameDifficulty _difficulty = GameDifficulty.medium;
  List<PlayerSetupDraft> _players = [
    for (var i = 0; i < GameConfiguration.minPlayers; i++)
      PlayerSetupDraft(
        displayName: 'Player ${i + 1}',
        factionId: FactionId.values[i],
      ),
  ];
  String _seedText;
  bool _isReviewing = false;
  String? _startError;
  final int Function() _generateSeed;

  GameDifficulty get difficulty => _difficulty;

  /// Players in turn order.
  List<PlayerSetupDraft> get players => List.unmodifiable(_players);

  int get playerCount => _players.length;

  /// Raw text in the world seed field.
  String get seedText => _seedText;

  /// Whether the review step is showing.
  bool get isReviewing => _isReviewing;

  /// Error reported when starting a game fails, if any.
  String? get startError => _startError;

  bool get canDecreasePlayers => _players.length > minPlayers;
  bool get canIncreasePlayers => _players.length < maxPlayers;

  /// Parsed seed, or `null` when the seed text is not an accepted integer.
  int? get seed {
    final text = _seedText.trim();
    if (!_seedPattern.hasMatch(text)) return null;
    final value = int.tryParse(text);
    if (value == null || !SeedGenerator.isAccepted(value)) return null;
    return value;
  }

  /// Validation message for the seed field, or `null` when valid.
  String? get seedError {
    if (_seedText.trim().isEmpty) return AppStrings.seedRequiredError;
    if (seed == null) {
      return AppStrings.seedInvalidError(minSeed, maxSeed);
    }
    return null;
  }

  /// Whether another player (not [index]) already selected [faction].
  bool isFactionTakenByOther(int index, FactionId faction) {
    for (var i = 0; i < _players.length; i++) {
      if (i != index && _players[i].factionId == faction) return true;
    }
    return false;
  }

  /// Index of the other player holding [faction], or `null` if it is free.
  int? holderOfFaction(FactionId faction, {int? exceptIndex}) {
    for (var i = 0; i < _players.length; i++) {
      if (i != exceptIndex && _players[i].factionId == faction) return i;
    }
    return null;
  }

  /// Validation message for player [index]'s display name, or `null`.
  String? nameErrorFor(int index) {
    if (index < 0 || index >= _players.length) return null;
    if (_players[index].displayName.trim().isEmpty) {
      return AppStrings.playerNameRequiredError(index + 1);
    }
    return null;
  }

  /// Whether two players currently hold the same faction.
  bool get hasDuplicateFactions {
    final seen = <FactionId>{};
    for (final player in _players) {
      if (!seen.add(player.factionId)) return true;
    }
    return false;
  }

  /// All configuration problems, in display order.
  List<String> get validationErrors {
    final errors = <String>[];
    if (_players.length < minPlayers || _players.length > maxPlayers) {
      errors.add(
        _players.length < minPlayers
            ? AppStrings.setupCountMinHint
            : AppStrings.setupCountMaxHint,
      );
    }
    for (var i = 0; i < _players.length; i++) {
      final error = nameErrorFor(i);
      if (error != null) errors.add(error);
    }
    if (hasDuplicateFactions) {
      errors.add(AppStrings.setupDuplicateFactionError);
    }
    final seedProblem = seedError;
    if (seedProblem != null) errors.add(seedProblem);
    return errors;
  }

  bool get isValid => validationErrors.isEmpty;

  /// The engine configuration for the current draft, or `null` when invalid.
  GameConfiguration? buildConfiguration() {
    if (!isValid) return null;
    return GameConfiguration(
      seed: seed!,
      difficulty: _difficulty,
      players: [
        for (var i = 0; i < _players.length; i++)
          PlayerProfile(
            id: 'p${i + 1}',
            displayName: _players[i].displayName.trim(),
            factionId: _players[i].factionId,
          ),
      ],
    );
  }

  void setDifficulty(GameDifficulty difficulty) {
    if (_difficulty == difficulty) return;
    _difficulty = difficulty;
    _startError = null;
    notifyListeners();
  }

  /// Changes the player count within 2–8, preserving existing rows and
  /// assigning new rows the next unused faction. Returns `false` and changes
  /// nothing for counts outside the allowed range.
  bool setPlayerCount(int count) {
    if (count < minPlayers || count > maxPlayers) return false;
    if (count == _players.length) return true;
    final updated = List<PlayerSetupDraft>.of(_players);
    if (count < updated.length) {
      updated.removeRange(count, updated.length);
    } else {
      for (var i = updated.length; i < count; i++) {
        final taken = updated.map((player) => player.factionId).toSet();
        final faction = FactionId.values.firstWhere(
          (candidate) => !taken.contains(candidate),
        );
        updated.add(
          PlayerSetupDraft(displayName: 'Player ${i + 1}', factionId: faction),
        );
      }
    }
    _players = updated;
    _startError = null;
    notifyListeners();
    return true;
  }

  /// Selects [faction] for player [index].
  ///
  /// Duplicate faction selections are rejected: the draft is left unchanged
  /// and `false` is returned.
  bool setFaction(int index, FactionId faction) {
    if (index < 0 || index >= _players.length) return false;
    if (_players[index].factionId == faction) return true;
    if (isFactionTakenByOther(index, faction)) return false;
    _players = [
      for (var i = 0; i < _players.length; i++)
        if (i == index)
          _players[i].copyWith(factionId: faction)
        else
          _players[i],
    ];
    _startError = null;
    notifyListeners();
    return true;
  }

  void setDisplayName(int index, String displayName) {
    if (index < 0 || index >= _players.length) return;
    if (_players[index].displayName == displayName) return;
    _players = [
      for (var i = 0; i < _players.length; i++)
        if (i == index)
          _players[i].copyWith(displayName: displayName)
        else
          _players[i],
    ];
    _startError = null;
    notifyListeners();
  }

  void setSeedText(String text) {
    if (_seedText == text) return;
    _seedText = text;
    _startError = null;
    notifyListeners();
  }

  /// Replaces the seed text with a newly generated seed and returns it.
  int generateSeed() {
    final value = _generateSeed();
    _seedText = '$value';
    _startError = null;
    notifyListeners();
    return value;
  }

  /// Moves to the review step when the draft is valid.
  bool goToReview() {
    if (!isValid) {
      _startError = null;
      notifyListeners();
      return false;
    }
    _isReviewing = true;
    _startError = null;
    notifyListeners();
    return true;
  }

  /// Returns to the configuration step.
  void backToEdit() {
    if (!_isReviewing) return;
    _isReviewing = false;
    notifyListeners();
  }

  /// Validates the draft, initializes the game through the engine, and
  /// returns the new immutable state, or `null` when the configuration is
  /// rejected. Engine validation errors are stored in [startError].
  GameState? startGame() {
    final configuration = buildConfiguration();
    if (configuration == null) {
      _startError = validationErrors.first;
      notifyListeners();
      return null;
    }
    try {
      final state = GameInitializer.initialize(configuration);
      _startError = null;
      notifyListeners();
      return state;
    } on GameSetupException catch (error) {
      _startError = error.message;
      notifyListeners();
      return null;
    }
  }
}
