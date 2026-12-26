# game_engine

Pure Dart implementation of the domain model and rules of Ashes of the Crown.

## Rules

- No Flutter, `dart:ui`, `dart:io`, `dart:ffi`, or networking imports.
- No dependency on `core`, `presentation`, `features`, or `infrastructure`.
  Files inside `game_engine` may import each other.
- Deterministic: the same configuration, seed, and state always produce the
  same result. Rules use only the engine-owned `SeededRandom`; the only
  entropy source is the explicit `SeedGenerator.generate()` helper used to
  propose a new seed before a game is created.
- All economic, building, and turn rules live here, never in UI or player
  models.

`game_engine.dart` is the public barrel for the layer. The architecture test in
`test/architecture/layer_boundaries_test.dart` enforces the purity rule.

## Status — Milestone 4: First Playable Game

Implemented on top of the Milestone 2 and 3 foundation:

- **Rounds and active player** — `GameState` carries `round` (starts at 1) and
  `activePlayerIndex` (starts at 0), with `activePlayer`, `activePlayerId`,
  `isActivePlayer`, and `isLastPlayerOfRound`.
- **Turn resolution** — `TurnManager.endTurn` advances the active player in
  configured order; after the last player it resolves the economic cycle for
  every player, increments the round, and returns to the first player. Results
  are returned as a `TurnEndResult`.
- **Turn-aware commands** — `GameCommands.constructBuilding`,
  `upgradeBuilding`, and `endTurn` require the acting player to be the active
  player (`GameCommandError.notActivePlayer`) and delegate to the validated
  rules and turn manager.
- **Action assessments** — `ConstructionRules.assessConstruction` and
  `assessUpgrade` return a `BuildingActionAssessment` with requirement
  evaluations, cost, shortfall, blocking reason, and affordability without
  throwing for rule failures; the original construct/upgrade methods keep
  their behavior and messages.
- **Maintenance insolvency** — `EconomicCycle.resolve(state)` equals
  `EconomicCycle.run(state)` while solvent and otherwise liquidates buildings
  deterministically at 50% of invested value until upkeep is affordable,
  recording shortfall, liquidations, and proceeds in the report. `run` still
  throws `EconomicCycleException` on insolvency.
- **Seed generation** — `SeedGenerator.generate({int? entropy})` returns a
  positive 32-bit seed; `isAccepted` validates the accepted range
  (`-2147483648` to `4294967295`).
- **Player controllers** — `PlayerProfile.controller` is `human` or `ai`; setup
  rejects non-human players with `unsupportedPlayerController` because AI is
  not implemented.

Intentionally not implemented yet: AI opponents, conquest, military movement,
combat, diplomacy, contracts, loans, advanced markets, research effects, faction
doctrine effects, save/load, and player-hosted multiplayer.

## Building catalog

`BuildingCatalog.all` is the single source of building data. Every building has
three development levels; each `BuildingLevelDefinition` carries:

- `cost` — construction cost at level 1, upgrade cost for later levels;
- `production` — resources added per economic cycle;
- `maintenance` — resources required per economic cycle;
- `marketIncome` — Crowns of commercial income applied after maintenance;
- `defence` / `researchCapacity` — domain statistics (no combat/research effect);
- `requirements` — minimum settlement development level, optional required
  building/level, and optional required terrain.

Level-1 summary:

| Building | Role | L1 cost | L1 output / income | L1 upkeep | Notes |
| --- | --- | --- | --- | --- | --- |
| Farm | Production | 20 CR, 10 Timber | 6 Grain | 2 CR | Levels 2–3: 10 / 15 Grain |
| Lumber Camp | Production | 20 CR, 5 Stone | 5 Timber | 2 CR | Levels 2–3: 8 / 12 Timber |
| Iron Mine | Production | 25 CR, 15 Timber | 4 Iron | 3 CR | Levels 2–3: 7 / 10 Iron |
| Quarry | Production | 25 CR, 15 Timber | 5 Stone | 3 CR | Levels 2–3: 8 / 12 Stone |
| Market | Commerce | 30 CR, 20 Timber, 10 Stone | 8 CR income | 2 CR | Levels 2–3: 14 / 22 CR |
| Port | Commerce | 40 CR, 30 Timber, 15 Stone | 10 CR income | 3 CR | Coastal only; L2 requires Market L1, L3 requires Market L2 |
| Fortress | Defence | 35 CR, 10 Timber, 25 Stone | 8 defence | 4 CR | Levels 2–3: 14 / 22 defence |
| University | Research | 40 CR, 20 Stone, 5 Luxury Goods | 3 research capacity | 4 CR | Levels 2–3: 6 / 10 capacity; no research effect yet |

Upgrade costs, higher-level production, maintenance, and requirements are data
in `buildings/building_catalog.dart`. Rules never hardcode building values.

## Settlements, territories, and domains

- A `Settlement` has a unique id, a name, its `RegionId`, and an immutable
  canonical list of at most one building per `BuildingType`. Its
  `developmentLevel` is `1 + sum(building levels)`; an empty settlement is
  level 1 and a new settlement with a level-1 Farm is level 2. Its `assetValue`
  is the cumulative catalog cost of its buildings' construction and upgrades.
- A `Territory` represents one region: `ownerId` (nullable) and its settlements.
  Unclaimed territories cannot contain settlements, settlements must match the
  territory's region, and settlement ids are unique within a territory (and
  globally validated by `GameState`). A populated territory cannot be
  unclaimed.
- `GameState` holds `players` in turn order and exactly one `Territory` per
  `RegionId`, plus the seeded `World` and difficulty. Existing lookup helpers
  (`playerById`, `ownerIdOf`, `ownerOf`, `regionsOwnedBy`, `unclaimedRegions`,
  `regionOwners`) are preserved, alongside `settlements`, `settlementById`,
  `settlementsOwnedBy`, `territoryOf`, `copyWith`, and `domains`.
- `GameState.domainOf(playerId)` returns an independent immutable
  `PlayerDomain` snapshot containing:
  - `resources` / `treasury`;
  - owned `regions` and `settlements`;
  - `buildings` and development levels;
  - `economy` (`production`, `maintenance`, `marketIncome` from
    `EconomyCalculator`);
  - `statistics` (`regionCount`, `settlementCount`, `buildingCount`,
    `buildingLevels`, `developmentLevel`, `defence`, `researchCapacity`,
    `assetValue`, and `totalEconomicValue` = liquid value + asset value).

## Construction and upgrades

`ConstructionRules.constructBuilding(state, playerId:, settlementId:, type:)`
and `ConstructionRules.upgradeBuilding(...)` validate, in order:

1. the player exists, the settlement exists, and the settlement's region is
   owned by that player;
2. the building is absent (construction) or present and below maximum level
   (upgrade);
3. catalog requirements for the target level: minimum settlement development
   level, required terrain, and required building/level;
4. affordability of the exact level cost.

Success returns a new `GameState` with the cost deducted and the settlement
updated; the original state is never modified. Failures throw
`ConstructionException` with a typed `ConstructionError` and, for insufficient
resources, the exact `shortfall` inventory. Construction and upgrades conserve
total economic value (spent resources become equal catalog asset value).

## Basic economic cycle

`EconomicCycle.run(state)` processes players in turn order, deterministically:

1. calculate building production, maintenance, and market income from the
   player's owned settlements (`EconomyCalculator.summarize`);
2. add produced resources to the player's inventory;
3. validate affordability and deduct maintenance; if the player cannot pay
   after production is added, `EconomicCycleException` reports the player id
   and exact shortfall and no updated state is returned;
4. add Crown market income from Markets and Ports;
5. commit the result as a new `GameState` whose inventories are guaranteed
   non-negative by `ResourceInventory`.

Market income is applied after maintenance, so it cannot cover an unpaid
upkeep shortfall in the same cycle. `EconomicCycleResult` contains the new
state and an `EconomicCycleReport` per player (production, maintenance, market
income, resources before and after). `EconomicCycle.advance(state)` is a
convenience returning only the new state. Regional base yields, faction
doctrines, and difficulty do not affect the cycle in this milestone.

## Ownership and adjacency

`OwnershipRules.changeRegionOwner(state, regionId:, newOwnerId:)` returns an
immutable state with a validated owner change: the new owner must exist (or be
`null` to unclaim), populated regions cannot be unclaimed, reassigning a region
transfers its settlements with it, and assigning the same owner is a no-op.
There is no conquest or military movement logic.

`RegionAdjacency` defines the fixed symmetric land borders among all eight
regions and verifies the map is connected. `World.neighborsOf` and
`World.areAdjacent` delegate to it. Region terrain yields remain seeded
opportunities for future choices and are not added to starting wealth or the
basic economic cycle.

## Starting fairness

Every player begins with:

- `StartingEconomy.standard` (100 Crown, 50 Grain, 40 Timber, 30 Iron,
  30 Stone, 10 Luxury Goods, 20 Influence; 560 CR liquid value), unchanged;
- one `StartingDomain` settlement (`<playerId>-seat`, named
  `<Region> Seat`) containing one identical level-1 Farm;
- identical settlement asset value (40 CR), starting economy (6 Grain
  production, 2 Crown maintenance, 0 market income), development level 2, and
  total domain economic value of **600 CR**.

Starting domains are identical across all factions, difficulties, seeds, and
assigned regions. Regions differ in terrain and base yields, which are kept as
future opportunities rather than arbitrary starting wealth.

## Layout

```text
game_engine.dart              Public barrel (the only file the app imports).
buildings/
  building.dart               BuildingType, BuildingRole, requirements,
                              level definitions, Building/definition models.
  building_catalog.dart       Central per-level costs, production, upkeep,
                              income, defence, research, requirements.
domains/
  player_domain.dart          PlayerDomain snapshot and DomainStatistics.
economy/
  domain_economy.dart         DomainEconomy and EconomyCalculator.
  economic_cycle.dart         EconomicCycle, result, reports, exception.
factions/
  faction.dart                Unchanged faction definitions and metadata.
  faction_catalog.dart        The eight factions as const data.
game/
  game_configuration.dart     Seed, difficulty, player profiles.
  game_difficulty.dart        Easy, Medium, Hard.
  game_initializer.dart       Validated world, ownership, starting domains.
  game_setup_exception.dart   GameSetupError and GameSetupException.
  game_setup_validator.dart   Player count, profile, id, faction rules.
  game_state.dart             Immutable state, territories, ownership lookups,
                              domain snapshots.
  player_profile.dart         Player id, display name, faction choice.
  player_state.dart           Profile and resource inventory with copyWith.
  starting_domain.dart        Shared faction-independent starting settlement.
  territory.dart              Region owner and settlement placement.
internal/
  equality.dart               Internal list/map equality helpers.
random/
  seeded_random.dart          Platform-independent xorshift32 generator.
resources/
  resource_type.dart          Seven resources, codes, unit values.
  resource_inventory.dart     Immutable inventory, arithmetic, shortfall.
  starting_economy.dart       Shared opening allocation.
rules/
  construction_rules.dart     Validated immutable build/upgrade actions.
  ownership_rules.dart        Validated immutable region ownership changes.
settlements/
  settlement.dart             Settlement buildings, development, asset value.
world/
  region.dart                 RegionId, TerrainType, Region.
  region_adjacency.dart       Fixed symmetric connected regional map.
  world.dart                  Aetherion world value object + adjacency helpers.
  world_generator.dart        Seeded regional yield generation.
```

## Future layout (added when needed)

- `rules/` — turn order, action legality, combat, scoring.
- `commands/` — player intents and their deterministic resolution.
- `events/` — facts emitted by the engine for UI, logs, and future network
  replication.
