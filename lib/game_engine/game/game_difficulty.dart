/// The three supported difficulty settings.
///
/// Difficulty is stored with the game configuration and state so future AI,
/// events, and scoring can consult it. It never changes a faction's starting
/// resources.
enum GameDifficulty {
  easy('Easy', 'A relaxed challenge for learning the game.'),
  medium('Medium', 'The standard balance of challenge and opportunity.'),
  hard('Hard', 'A demanding challenge with little room for error.');

  const GameDifficulty(this.displayName, this.description);

  final String displayName;
  final String description;
}
