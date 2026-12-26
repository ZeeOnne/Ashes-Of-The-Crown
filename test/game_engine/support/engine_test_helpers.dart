import 'package:ashes_of_the_crown/game_engine/game_engine.dart';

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

PlayerState playerState(
  String id,
  FactionId faction, {
  ResourceInventory? resources,
}) {
  return PlayerState(
    profile: profile(id, faction),
    resources: resources ?? StartingEconomy.forNewPlayer(),
  );
}

ResourceInventory inventory({
  int crown = 0,
  int grain = 0,
  int timber = 0,
  int iron = 0,
  int stone = 0,
  int luxuryGoods = 0,
  int influence = 0,
}) {
  return ResourceInventory(
    crown: crown,
    grain: grain,
    timber: timber,
    iron: iron,
    stone: stone,
    luxuryGoods: luxuryGoods,
    influence: influence,
  );
}

List<Territory> territoriesFor({
  required Map<RegionId, String?> owners,
  Map<RegionId, List<Settlement>> settlements = const {},
}) {
  return [
    for (final regionId in RegionId.values)
      Territory(
        regionId: regionId,
        ownerId: owners[regionId],
        settlements: settlements[regionId] ?? const [],
      ),
  ];
}

GameState customState({
  int seed = 2026,
  List<PlayerState>? players,
  required Map<RegionId, String?> owners,
  Map<RegionId, List<Settlement>> settlements = const {},
  World? world,
}) {
  return GameState(
    seed: seed,
    difficulty: GameDifficulty.medium,
    world: world ?? WorldGenerator.generate(seed),
    players: players ?? [playerState('p0', FactionId.houseValtherion)],
    territories: territoriesFor(owners: owners, settlements: settlements),
  );
}
