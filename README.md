# Ashes of the Crown

An original medieval fantasy strategy board game built with Flutter, targeting
Windows desktop first while keeping Android and iOS supported.

> **Status — Milestone 7: Player-Hosted Direct LAN Multiplayer.**
> The project skeleton, architecture, theme, and main menu remain in place. On
> top of the Milestone 2 world, factions, resources, and initialization, the
> Milestone 3 domains, buildings, and basic economy, the complete local
> hot-seat loop (New Game setup wizard, dashboard, engine-validated construction
> and upgrades, deterministic turns/rounds, economic cycle and reports,
> insolvency liquidation), and the Milestone 6 lobby domain and screens,
> Milestone 7 adds **real direct LAN play over TCP**: one PC hosts an
> authoritative lobby on a configurable port, other PCs on the same local
> network join by IP/port and ruler name, and lobby/gameplay commands are
> validated and broadcast by the host. This is **LAN-only** player-hosted play:
> cloud services, matchmaking, invitation codes, NAT traversal/relay,
> reconnect/surrender, AI opponents, save/load, combat, diplomacy, trading, and
> advanced economy systems remain intentionally **not** implemented.

## Highlights

- **Cross-platform shell** — `windows`, `android`, and `ios` runners generated
  from one Flutter project.
- **Pure Dart game engine** — `lib/game_engine` is sealed off from Flutter and
  every other layer. It contains the deterministic domain model and rules and
  imports only the Dart SDK.
- **Seeded, deterministic world and adjacency** — the continent of Aetherion,
  its eight predefined regions, regional resource yields, starting-region
  ownership, and a fixed symmetric connected regional adjacency map. The same
  seed always produces the same initial state.
- **Player domains and buildings** — each player has an independent domain
  snapshot with treasury/resources, owned regions and settlements, buildings
  and development levels, production/maintenance information, and domain
  statistics. Eight buildings (Farm, Lumber Camp, Iron Mine, Quarry, Market,
  Port, Fortress, University) are defined as centralized three-level catalog
  data with costs, output, maintenance, and requirements.
- **Deterministic basic economy** — production is added, maintenance is
  validated and deducted, Market/Port income is applied, and inventories are
  guaranteed non-negative. Construction, upgrades, and ownership changes are
  immutable validated state transitions.
- **Eight asymmetric factions, equal start** — every faction has a unique
  identity, doctrine, strengths, weaknesses, and balance ratings, while all
  players begin with the same resources (560 CR liquid), the same level-1 Farm
  settlement, and the same total domain economic value (600 CR).
- **Feature-based UI** — `lib/features/new_game/` (setup wizard and controller)
  and `lib/features/game/` (dashboard, dialogs, and controller) sit beside
  `lib/features/main_menu/`, with shared visual primitives in
  `lib/presentation/`.
- **First playable loop** — configure a game, review the turn order, start a
  campaign, inspect settlements and buildings, construct and upgrade with
  engine validation, end turns in configured order, and resolve the economic
  cycle at the end of every round with a per-player report.
- **Player-hosted direct LAN multiplayer** — host an authoritative TCP lobby on
  a configurable port (default `40404`), share the LAN address shown in the
  lobby, or join by IP/port and ruler name. The host assigns unique player IDs,
  broadcasts live lobby and game state, enforces capacity, unique factions,
  readiness and host-only actions, and validates every gameplay command with
  the existing engine rules. Clients choose their own faction/readiness, wait
  for their turn, and see useful errors or session-ended notices. No extra
  networking packages are used; scope is the local network only (no cloud,
  matchmaking, NAT traversal, relay, or reconnect).
- **Dark medieval fantasy theme** — antique gold on ember-lit night, a painted
  heraldic crown crest, a procedural citadel backdrop, and bundled Cinzel and
  EB Garamond typefaces. No bitmap artwork is required.
- **English UI** — all copy is centralized and the app locale is fixed to `en`.
- **Minimal dependencies** — only the Flutter SDK at runtime; no third-party
  packages.

## Requirements

| Tool | Version / notes |
| --- | --- |
| Flutter | 3.47.5 stable (Dart 3.13.4). The package requires Dart `^3.13.4`. |
| Windows build | Visual Studio 2022 (or Build Tools) with the **Desktop development with C++** workload: MSVC, CMake, and the Windows 10/11 SDK. |
| Android build | Android SDK and a JDK 17+ toolchain. |
| iOS build | macOS with Xcode (iOS builds cannot be produced on Windows). |

## Getting started

```powershell
# Restore dependencies
flutter pub get

# Run on Windows desktop
flutter run -d windows

# Static analysis and tests
flutter analyze
flutter test

# Release build for Windows
flutter build windows --release
```

Use `flutter devices` to list available targets. On macOS, run the iOS target
with `flutter run -d ios`; Android devices/emulators work with
`flutter run -d <device-id>`.

## Project structure

```text
lib/
  main.dart                         Entry point; runs AshesOfTheCrownApp.
  app/
    app.dart                        Composition root: MaterialApp, dark theme,
                                    English locale, and MainMenuPage as home.
  core/
    constants/app_info.dart         App version metadata.
    localization/app_strings.dart   All English UI copy and the Locale('en').
    theme/
      app_colors.dart               Night, ember, gold, and parchment palette.
      app_text_styles.dart          Cinzel / EB Garamond factories for the
                                    bundled variable fonts.
      app_theme.dart                ThemeData: Material 3, dark scheme,
                                    typography, snackbar styling.
  features/
    main_menu/
      presentation/
        main_menu_page.dart         Main menu screen and menu actions.
        widgets/
          crown_emblem.dart         Procedurally painted heraldic crest.
          game_title.dart           Stacked wordmark and tagline.
          menu_button.dart          Primary/secondary menu button styling.
    new_game/
      application/
        new_game_controller.dart    ChangeNotifier draft controller: settings,
                                    players, factions, seed, validation.
      presentation/
        new_game_page.dart          Two-step setup wizard (Configure, Review).
        widgets/
          setup_controls.dart       Shared setup controls and field styling.
          setup_configure_step.dart Difficulty, players, factions, seed.
          setup_review_step.dart    Configuration and turn-order summary.
    game/
      application/
        game_controller.dart        ChangeNotifier session controller: state,
                                    commands, round summaries, messages.
      presentation/
        game_page.dart              Per-player management dashboard and
                                    dialog/leave orchestration.
        game_formatting.dart        Pure formatting helpers for the dashboard.
        dialogs/
          dialog_parts.dart         Cost, requirement, effect, notice widgets.
          building_detail_dialog.dart  Building ledger and level progression.
          action_confirm_dialog.dart   Pre-commit confirmation with costs.
          economic_report_dialog.dart  Round-end economic results per player.
        widgets/
          game_button.dart          Gold/ghost/danger button styling.
          game_panel.dart           Panels, headings, stat tiles, badges.
          game_dialog_frame.dart    Shared dialog frame and section headings.
          game_top_bar.dart         Active ruler, round, turn, End Turn, Leave.
          resource_bar.dart         Treasury and all six resource holdings.
          domain_overview_panel.dart  Domain statistics and turn order.
          settlement_panel.dart     Selected settlement selector and heading.
          building_cards.dart       Standing and available building cards.
          economy_panel.dart        Production, upkeep, income, projection.
          building_visuals.dart     Building icons, role colors, level pips.
          resource_visuals.dart     Resource/terrain icons and chips.
  game_engine/
    game_engine.dart                Public barrel for the pure Dart engine.
    README.md                       Engine rules, catalog, economy, and layout.
    buildings/
      building.dart                 BuildingType, role, requirements, level
                                    data, definition, and building models.
      building_catalog.dart         Central per-level costs, production,
                                    maintenance, income, and requirements.
    domains/
      player_domain.dart            PlayerDomain snapshot and statistics.
    economy/
      domain_economy.dart           DomainEconomy and EconomyCalculator.
      economic_cycle.dart           Deterministic cycle, reports, exceptions,
                                    and maintenance-crisis liquidation.
    factions/
      faction.dart                  FactionId, FactionDefinition, doctrine,
                                    balance ratings, strengths, weaknesses.
      faction_catalog.dart          The eight established factions as const data.
    game/
      game_configuration.dart       Seed, difficulty, and player list.
      game_difficulty.dart          Easy, Medium, Hard.
      game_initializer.dart         Validated, deterministic game creation
                                    including one starting settlement each.
      game_setup_exception.dart     Typed setup validation errors.
      game_setup_validator.dart     Player-count, profile, and uniqueness rules.
      game_state.dart               Immutable state, round/active player,
                                    territories, ownership, domain snapshots.
      player_profile.dart           Player id, display name, faction, controller.
      player_state.dart             Profile plus resource inventory.
      seed_generator.dart           Timestamp-entropy seed generation helper.
      starting_domain.dart          Shared level-1 Farm starting settlement.
      territory.dart                Region owner, settlement placement.
    internal/
      equality.dart                 Deep equality helpers (not exported).
    multiplayer/
      lobby*.dart                   Lobby domain: immutable waiting-room state,
                                    players, settings, validation, errors.
      networking_contracts.dart     Pure-Dart transport contracts, events,
                                    command requests, session factory registry.
      hosted_game_session.dart      Authoritative host coordinator reusing
                                    Lobby, GameInitializer, and GameCommands.
    random/
      seeded_random.dart            Deterministic xorshift32 generator.
    resources/
      resource_type.dart            Seven resources with codes and unit values.
      resource_inventory.dart       Immutable typed inventory, arithmetic,
                                    and shortfall calculation.
      starting_economy.dart         Shared, faction-independent opening bundle.
    rules/
      construction_rules.dart       Validated immutable build/upgrade actions
                                    and non-throwing action assessments.
      ownership_rules.dart          Validated immutable ownership changes.
    settlements/
      settlement.dart               Buildings, development level, asset value.
    turns/
      turn_manager.dart             Deterministic End Turn and round progression.
      game_commands.dart            Turn-aware actor-validated command layer.
    world/
      region.dart                   RegionId, TerrainType, Region.
      region_adjacency.dart         Fixed symmetric connected regional map.
      world.dart                    Aetherion world value object.
      world_generator.dart          Seeded region yield generation.
  infrastructure/
    networking/
      message_framer.dart           4-byte big-endian length-prefixed framing.
      protocol.dart                 Versioned JSON envelope codec and errors.
      serialization.dart            Full lobby/game-state JSON round-trip.
      lan_host_server.dart          Authoritative dart:io TCP host server.
      lan_client_connection.dart    dart:io TCP client session.
      tcp_multiplayer_session_factory.dart  Composition wired into the app.
  presentation/
    widgets/
      ember_backdrop.dart           Procedural night sky, embers, and ruined
                                    citadel silhouettes.
      ornamental_divider.dart       Gold rule with a central diamond.
  shared/                           Pure Dart, layer-agnostic helpers (README).
assets/
  fonts/
    cinzel/                         Cinzel variable font + OFL.txt.
    eb_garamond/                    EB Garamond variable + italic + OFL.txt.
test/
  app/app_test.dart                 Locale and theme configuration.
  features/
    main_menu/                      Main menu widget, keyboard, and exit tests.
    new_game/                       New Game controller and wizard widget tests.
    game/                           Game controller and dashboard widget tests.
  game_engine/
    buildings/                      Catalog data, cost, output, and requirement tests.
    commands/                       Turn-aware command validation tests.
    domains/                        Domain contents, statistics, and fairness.
    economy/                        Production, maintenance, income, cycle order,
                                    and insolvency liquidation tests.
    factions/                       Faction catalog completeness and uniqueness.
    game/                           Setup, validation, determinism, fairness, and
                                    seed generation tests.
    random/                         Seeded generator determinism and ranges.
    resources/                      Resource types, inventory, and valuation.
    rules/                          Construction, upgrades, ownership validation.
    settlements/                    Settlement, territory, and starting domain.
    support/                        Shared test helpers (not production code).
    turns/                          Turn order and round progression tests.
    world/                          Aetherion regions, adjacency, seeded worlds.
  architecture/                     Automated layer-boundary checks.
android/  ios/  windows/            Platform runners generated by Flutter.
```

Feature code is split into `application/` (controllers and state orchestration)
and `presentation/` (screens and widgets). Controllers are Flutter
`ChangeNotifier`s that own immutable engine state, call engine APIs, and expose
read-only getters; widgets listen to controllers, render snapshots, and send
commands. Shared, reusable UI primitives go in `lib/presentation/`; clean ports
that later need persistence live with `game_engine` or `shared`, with
implementations in `infrastructure`.

## Architecture

### Layers and dependency rules

| Layer | Location | May depend on | Responsibility |
| --- | --- | --- | --- |
| `game_engine` | `lib/game_engine/` | Dart SDK only (plus its own files) | World, factions, resources, initialization, and future rules/state/commands. No Flutter, `dart:ui`, `dart:io`, `dart:ffi`, or networking. |
| `shared` | `lib/shared/` | Dart SDK only | Layer-agnostic building blocks (results, identifiers, deterministic helpers). |
| `core` | `lib/core/` | Flutter, Dart, `shared` | Theme, localization, constants, app-wide foundation. |
| `presentation` | `lib/presentation/` | Flutter, `core`, `shared` | Reusable UI primitives shared across features. |
| `features` | `lib/features/` | `core`, `presentation`, `shared`, public `game_engine` API | Feature screens, widgets, and feature-level logic. Never `infrastructure` directly. |
| `infrastructure` | `lib/infrastructure/` | `game_engine`, `shared`, `core`, platform APIs | Adapters: saves, settings, and future multiplayer transports. No UI. |
| `app` | `lib/app/`, `lib/main.dart` | Any layer | Composition root; wires adapters and features together. |

These rules are enforced by
[`test/architecture/layer_boundaries_test.dart`](test/architecture/layer_boundaries_test.dart),
which scans every Dart file under `lib/` and fails on forbidden imports.

### Keeping the engine pure

- `game_engine` uses only the Dart SDK. It never imports Flutter, `dart:ui`, or
  `dart:io`, so it can run in plain Dart tests, inside the app, or in a future
  host process without changes.
- Engine logic is deterministic: the same state, commands, and seed always
  produce the same result.
- The Flutter UI will render snapshots of engine state and send commands; it
  does not contain rules.

### Player-hosted direct LAN multiplayer (Milestone 7)

Milestone 7 implements LAN-only, player-hosted play with `dart:io` TCP and no
extra packages, keeping the same layer boundaries:

1. **Engine** — remains pure Dart. `lib/game_engine/multiplayer/` defines the
   lobby domain, the transport-agnostic session contracts (`MultiplayerHostSession`,
   `MultiplayerClientSession`, `MultiplayerSessionFactory`, structured events
   and command requests), and `HostedGameSession`, which applies lobby changes
   and gameplay commands through the existing `Lobby`, `GameInitializer`, and
   `GameCommands` rules.
2. **Protocol** — messages are UTF-8 JSON envelopes with `version`, `type`,
   `messageId`, optional `replyTo`/`sessionId`/`senderId`, and a `payload`;
   frames use a 4-byte big-endian length prefix (max 256 KiB) and are
   reassembled from arbitrary TCP chunks. Unsupported versions, malformed
   envelopes/frames and invalid payloads are rejected with structured errors.
3. **Infrastructure** — `lib/infrastructure/networking/` contains the TCP
   `LanHostServer` (binds `0.0.0.0` on a configurable port, assigns guest IDs,
   validates every request against the socket's bound identity, broadcasts
   authoritative lobby/game snapshots, cleans up disconnects) and
   `LanClientConnection` (join by IP/port/name, request/response correlation,
   timeouts, leave/disconnect and session-ended handling), plus the message
   framer, protocol codec and lobby/game-state codecs.
4. **Features** — `features/multiplayer` and `features/game` depend only on the
   engine contracts: the lobby controller supports local preview, hosting and
   client modes; `GameController.networked` submits commands to the host and
   adopts only authoritative snapshots, gating commands on the local player's
   turn. The UI shows the real host server status, LAN address/port, a join
   form, live roster updates, waiting-for-turn banners, and session/error
   notices.
5. **App** — `lib/app/app.dart` registers the TCP `MultiplayerSessionFactory`
   at composition time; features never import `infrastructure`.

**Scope and limitations:** direct LAN only. There is no cloud service,
matchmaking, invitation code, NAT/STUN/TURN/relay, or internet play. The host
stops accepting connections when the lobby closes; a mid-game disconnect keeps
that ruler in the authoritative game state (no reconnect, AI takeover, or
surrender), and networked round-end shows a completion notice rather than the
hot-seat economic report dialog (the full round summary is not serialized).
Windows Firewall must allow the app the first time it hosts, and both PCs must
share a reachable local network. Validation is focused on Windows loopback and
the Windows release build.

## Domain model (Milestones 2–4)

All domain types are exported from
[`lib/game_engine/game_engine.dart`](lib/game_engine/game_engine.dart) and are
pure, immutable Dart values. Milestone 3 added buildings, settlements,
territories, player domains, construction and ownership rules, regional
adjacency, and the basic economic cycle; Milestone 4 adds rounds, active-player
tracking, turn resolution, command-level actor validation, non-throwing action
assessments, seed generation, and maintenance insolvency.

### World of Aetherion

`WorldGenerator.generate(seed)` creates the continent of **Aetherion** with
exactly eight regions in canonical order:

| # | Region | Terrain | Regional strength |
| --- | --- | --- | --- |
| 1 | Imperial Heartlands | Heartland | Balanced yields |
| 2 | Verdant Plains | Plains | Grain |
| 3 | Iron Mountains | Mountains | Iron and Stone |
| 4 | Eastern Coast | Coast | Luxury Goods |
| 5 | Oldwood | Forest | Timber |
| 6 | Southern Marches | Marches | Grain and Stone |
| 7 | Northern Bastion | Highlands | Stone and Iron |
| 8 | Scholar's Valley | Valley | Luxury Goods |

Each region stores its base material yields (`resourceYield`). Yields are rolled
from seed-specific ranges that reflect the region's terrain; Crown and
Influence are zero because they are not territorial yields. Ownership and
settlements are not part of `World`: they live in explicit `Territory` state
inside `GameState`.

`RegionAdjacency` defines fixed, symmetric land borders among all eight
regions. The graph has no self-links, includes every region, and is connected;
`World.neighborsOf` and `World.areAdjacent` expose it. It is geography only:
no movement or conquest rules exist yet. Regional yields and terrain remain
opportunities for future choices and are not added to starting wealth or the
automatic economic cycle.

### Factions

`FactionCatalog.all` defines all eight playable factions as `const` data:
`FactionDefinition` holds the id, name, domain, description, starting
`FactionDoctrine`, strengths, weaknesses, and a descriptive `FactionBalance`
(economy, military, diplomacy, intrigue, and research ratings on a 1–5 scale).
The ratings are metadata for future balancing, UI, and AI; they never modify
setup.

| Faction | Domain | Starting doctrine |
| --- | --- | --- |
| House Valtherion | Finance and commerce | The Golden Ledger |
| House Dravenhold | Military and fortifications | Iron Vow |
| House Elarion | Diplomacy and politics | Silver Tongue |
| House Thornwyck | Agriculture | Bountiful Harvest |
| House Blackmere | Industry and mining | Deep Furnace |
| House Veyr | Maritime trade | Tideborne Charters |
| House Nocteris | Espionage | Whispering Veil |
| House Solmaren | Research and technology | Unbroken Chain |

Doctrine effects are not active yet; the doctrine text describes the passive
ability that later milestones will implement in the relevant rules.

### Resources and the fairness rule

`ResourceType` defines the seven tracked resources. Each type carries a display
name, a short code, and a provisional unit value in Crowns used for economic
valuation.

| Resource | Code | Unit value (CR) |
| --- | --- | --- |
| Crown (treasury) | CR | 1 |
| Grain | GR | 2 |
| Timber | TM | 2 |
| Iron | IR | 3 |
| Stone | ST | 2 |
| Luxury Goods | LG | 5 |
| Influence | IN | 4 |

`ResourceInventory` is an immutable, typed bundle that always contains a
non-negative integer for every resource. It validates construction
(`fromMap` requires every type and rejects negative amounts), supports
`add`/`+`, `subtract`/`-`, `canAfford`, `totalUnits`, and
`totalEconomicValue`. Subtracting more than is available throws
`InsufficientResourcesException` with the exact shortfall.

**Fairness requirement:** every player begins with the same
`StartingEconomy.standard` inventory regardless of faction, doctrine,
difficulty, seed, or starting region:

| Crown | Grain | Timber | Iron | Stone | Luxury Goods | Influence | Total value |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 100 | 50 | 40 | 30 | 30 | 10 | 20 | **560 CR** |

`GameInitializer` never consults faction data when allocating resources, so no
doctrine can create unequal starting wealth or resources. This is covered by
automated tests that initialize all eight factions together and also test every
faction across every difficulty and multiple seeds.

Every player also receives one identical `StartingDomain` settlement
(`<playerId>-seat`) in their assigned region containing one level-1 Farm. The
Farm has a catalog asset value of 40 CR, so every domain begins with identical
starting economy (6 Grain production, 2 Crown maintenance, no market income),
development level 2, statistics, and total economic value of **600 CR**
(560 CR liquid + 40 CR assets). Starting settlement value does not depend on
faction, doctrine, difficulty, seed, or assigned region.

### Game initialization

```dart
final state = GameInitializer.initialize(
  GameConfiguration(
    seed: 2026,
    difficulty: GameDifficulty.medium,
    players: const [
      PlayerProfile(
        id: 'p1',
        displayName: 'Alice',
        factionId: FactionId.houseValtherion,
      ),
      PlayerProfile(
        id: 'p2',
        displayName: 'Bob',
        factionId: FactionId.houseDravenhold,
      ),
    ],
  ),
);
```

`GameSetupValidator` rejects configurations before any state is created:

- player counts outside **2–8** (`invalidPlayerCount`);
- empty or whitespace-only player ids or display names
  (`invalidPlayerProfile`);
- duplicate player ids (`duplicatePlayerId`);
- duplicate faction selections (`duplicateFaction`);
- non-human players (`unsupportedPlayerController`) — AI controllers are part
  of the model but not implemented in this milestone.

For a valid configuration, `GameInitializer`:

1. generates `World` from the seed;
2. shuffles the eight regions with a separate deterministic stream and grants
   one region to each player in turn order; remaining regions stay unclaimed
   (`null` owner), so a 2-player game has 2 owned and 6 unclaimed regions while
   an 8-player game claims all eight;
3. places one identical `StartingDomain` settlement with a level-1 Farm in
   each player's region;
4. gives every player a fresh copy of the standard starting inventory;
5. returns an immutable `GameState` containing the seed, difficulty, world,
   players in turn order, one `Territory` per region, `round` (starts at 1),
   and `activePlayerIndex` (starts at 0), with lookup helpers (`playerById`,
   `activePlayer`, `activePlayerId`, `isActivePlayer`, `isLastPlayerOfRound`,
   `ownerOf`, `ownerIdOf`, `regionsOwnedBy`, `unclaimedRegions`,
   `territoryOf`, `settlementById`, `settlementsOwnedBy`, `domainOf`, `domains`).

Difficulty (`GameDifficulty.easy`, `medium`, `hard`) is stored in the
configuration and state for future AI and scenario rules; it does not alter
starting resources, starting settlements, or the generated world.

### Settlements, buildings, and territories

- `Settlement` has a unique id, name, `RegionId`, and an immutable canonical
  list of buildings (at most one per type). `developmentLevel` is `1 + sum of
  building levels`; `assetValue` is the cumulative catalog cost of construction
  and upgrades.
- `BuildingCatalog.all` centralizes all eight buildings and their three
  development levels. Each level carries construction/upgrade cost, production,
  maintenance, market income, defence or research capacity where applicable,
  and requirements (minimum settlement development level, optional required
  building/level, optional terrain).

| Building | Role | Level-1 output | Level-1 upkeep | Notes |
| --- | --- | --- | --- | --- |
| Farm | Production | 6 Grain | 2 CR | Levels 2–3: 10 / 15 Grain |
| Lumber Camp | Production | 5 Timber | 2 CR | Levels 2–3: 8 / 12 Timber |
| Iron Mine | Production | 4 Iron | 3 CR | Levels 2–3: 7 / 10 Iron |
| Quarry | Production | 5 Stone | 3 CR | Levels 2–3: 8 / 12 Stone |
| Market | Commerce | 8 CR income | 2 CR | Levels 2–3: 14 / 22 CR income |
| Port | Commerce | 10 CR income | 3 CR | Coastal only; L2 requires Market L1, L3 requires Market L2 |
| Fortress | Defence | 8 defence | 4 CR | Levels 2–3: 14 / 22 defence |
| University | Research | 3 research capacity | 4 CR | Levels 2–3: 6 / 10 capacity; no research effect yet |

Level-1 costs are listed in the engine README; all per-level data lives in
`lib/game_engine/buildings/building_catalog.dart`.

- `Territory` holds a region's `ownerId` and its placed settlements. An
  unclaimed territory cannot contain settlements, a settlement's region must
  match its territory, and settlement ids are unique globally (validated by
  `GameState`).
- `ConstructionRules.constructBuilding` and `upgradeBuilding` validate player,
  settlement ownership, building presence/absence, catalog requirements, and
  affordability, then return a new immutable `GameState`; failures throw
  `ConstructionException` with a typed `ConstructionError` and exact shortfall.
  Spent resources become equal catalog asset value, conserving total economic
  value.
- `OwnershipRules.changeRegionOwner` validates immutable owner changes:
  existing owner only, a populated region cannot be unclaimed, reassignment
  transfers settlements with the region, and the same owner is a no-op. No
  conquest or military movement is implemented.

### Player domains and the basic economic cycle

`GameState.domainOf(playerId)` returns an immutable `PlayerDomain` snapshot
with resources/treasury, owned regions and settlements, buildings and
development levels, `DomainEconomy` (`production`, `maintenance`,
`marketIncome`), and `DomainStatistics` (region/settlement/building counts,
building levels, development level, defence, research capacity, asset value,
and total economic value).

`EconomicCycle.run(state)` processes players deterministically in turn order:

1. calculate building production, maintenance, and market income from owned
   settlements (`EconomyCalculator.summarize`);
2. add produced resources;
3. validate and deduct maintenance — if unaffordable after production,
   `EconomicCycleException` reports the player id and exact shortfall and no
   new state is returned;
4. apply Crown market income from Markets and Ports;
5. return a new `GameState` whose inventories are guaranteed non-negative by
   `ResourceInventory`.

Market income is applied after maintenance and cannot cover an unpaid shortfall
in the same cycle. `EconomicCycleResult` carries the state and an
`EconomicCycleReport` per player (production, maintenance, market income,
resources before/after). No randomness, doctrine, difficulty modifier, or
regional yield is applied.

`EconomicCycle.resolve(state)` is used by turns and the app. For a solvent
player it behaves exactly like `run`. If a player cannot pay maintenance after
production is added, the engine deterministically resolves the shortfall by
**emergency liquidation**: while upkeep is unaffordable, the building with the
highest current maintenance is sold (ties: higher cumulative invested value,
then canonical settlement/building order) and credited at **50% of its
invested catalog value (floored)** in Crowns, recomputing the economy after
each sale. The report records the exact `maintenanceShortfall`, each
`BuildingLiquidation` (settlement, building type, level, proceeds), and
`hadMaintenanceCrisis`; inventories never go negative. `resolve` throws
`EconomicCycleException` only if no building remains that can be liquidated.
`DomainEconomy.maintenanceShortfall(resources)` and `canSustain(resources)`
let the UI warn about upcoming shortfalls before a cycle runs.

### Turns, rounds, and commands

- `TurnManager.endTurn(state)` keeps the current round until the last player in
  the configured order ends their turn. When the last player ends, it runs
  `EconomicCycle.resolve` for all players, advances the round, and returns to
  the first player. It returns a `TurnEndResult` containing the new state, the
  player who ended the turn, the next player, whether a round completed, and
  the economic cycle result when one ran.
- `GameCommands` is the turn-aware command layer used by the app:
  `constructBuilding`, `upgradeBuilding`, and `endTurn` require the acting
  `playerId` to be the active player (`GameCommandError.notActivePlayer`
  otherwise) and otherwise delegate to `TurnManager`/`ConstructionRules`, whose
  behavior and error messages are unchanged.
- `ConstructionRules.assessConstruction` and `assessUpgrade` return a
  `BuildingActionAssessment` without throwing for rule failures. It exposes the
  target level data, cost, resource shortfall, requirement evaluations
  (label, current value, satisfied), the blocking error/message, and
  `isAllowed` / `isAffordable` / `requirementsMet` flags. The UI displays these
  assessments before any action is confirmed; the actual state transition is
  still performed by the engine.
- `SeedGenerator.generate()` produces a random positive 32-bit seed from a
  timestamp and `SeededRandom`; explicit seeds remain deterministic. Accepted
  seed values range from `-2147483648` to `4294967295`.
- `PlayerProfile.controller` is `PlayerController.human` or `ai`. Only human
  players are accepted in setup in this milestone; the field keeps the model
  ready for future AI seats.

### Determinism

- `SeededRandom` is an engine-owned xorshift32 generator, so sequences do not
  depend on `dart:math`'s `Random` implementation and stay stable across
  platforms and SDK versions. Zero and negative seeds are normalized
  deterministically.
- World generation and ownership assignment use separate random streams. A
  seed's world is therefore identical regardless of player count, factions, or
  difficulty.
- Initializing the same configuration twice produces equal `GameState` values.
- Construction, upgrades, ownership changes, and the economic cycle are pure
  immutable state transitions; repeating the same action from the same state
  always produces equal results.
- The engine still imports nothing from Flutter or any other application layer;
  the architecture test allows imports only from the Dart SDK or from within
  `game_engine` itself.

## Theme and visual design

- **Palette** (`lib/core/theme/app_colors.dart`): near-black warm night tones
  (`abyss`, `ink`, `charcoal`, `soot`), ember reds for heat, antique golds for
  heraldry, and parchment tones for text.
- **Typography** (`lib/core/theme/app_text_styles.dart`): Cinzel for titles,
  buttons, and labels; EB Garamond for taglines and body copy. Both are bundled
  variable fonts, so weights are applied through `fontVariations`.
- **Procedural artwork**: the crown crest, night sky, embers, ruined citadel,
  vignette, and ornamental dividers are drawn with `CustomPainter`/gradients.
  They stay crisp at any window size and add no image assets.

Both fonts are licensed under the SIL Open Font License 1.1; the license texts
are stored beside the font files in `assets/fonts/`.

## Main menu and first playable flow

The main menu is the same screen from Milestone 1. **New Game** now opens the
setup wizard.

| Action | Current behavior |
| --- | --- |
| New Game | Opens the two-step **New Game** setup wizard. |
| Load Game | Shows a notice that it is not available in this milestone (no save system exists yet). |
| Multiplayer | Opens **Choose how to play** with **Local Hot-seat** and **Online Multiplayer** → direct LAN hosting or joining by IP/port and ruler name. |
| Settings | Shows the same notice (no settings exist yet). |
| Exit | Closes the app: on Android/iOS via `SystemNavigator.pop()`; on desktop via the platform `System.exitApplication` request. |

Keyboard focus starts on **New Game**, so the menu can be driven with Tab/arrow
keys and Enter or Space. On short or narrow windows the content scrolls instead
of overflowing.

### New Game setup

`NewGameController` (`lib/features/new_game/application/`) owns the draft
configuration and is independent of the widgets:

- **Configure step**: difficulty cards (Easy/Medium/Hard), player count stepper
  (2–8), one display-name field and faction dropdown per player, and a seed
  field with a **Generate** button. Faction dropdowns disable factions already
  held by another player, and `setFaction` rejects duplicates as well. New rows
  receive the next unused faction; shrinking the count truncates rows. Defaults
  are Medium difficulty, two players (`Player 1` / `Player 2` with the first
  two factions), and seed `2026`.
- Inline validation covers blank display names and seed text (whitespace
  padding is trimmed; accepted integer range matches the engine). **Review**
  is blocked while the draft is invalid.
- **Review step**: read-only summary of difficulty, seed, player count, and
  the turn order with each ruler's seat, faction, domain, and starting
  holdings previewed through `GameInitializer.initialize`. **Back** returns to
  editing without losing input; **Start Campaign** creates the immutable
  `GameState` and replaces the setup route with the game dashboard.

### Management dashboard

`GameController` (`lib/features/game/application/`) wraps one `GameState`,
exposes `round`, `activePlayer`, `activeDomain`, `lastResult`,
`lastRoundSummary`, and executes `constructBuilding`, `upgradeBuilding`, and
`endTurn`. Every command goes through `game_engine`; expected failures return a
`GameCommandResult` with a message and leave the state object unchanged.

`GamePage` shows only the **active player's** management view:

- **Top bar**: active ruler name and faction, round number, turn position
  (`Turn X of N`), **End Turn** (labeled to make clear when it will resolve the
  round), and **Leave** (asks for confirmation before abandoning the game).
- **Resource bar**: treasury and all six resources with icons and colors.
- **Settlement panel**: tab selector when the player owns several settlements,
  settlement name/region, development, building, and asset values.
- **Buildings** (selected settlement): standing buildings with level pips,
  inspect and upgrade actions; available buildings with construct actions.
  Blocked actions show the engine's reason as text. Cards display cost and
  effect summaries.
- **Domain overview**: counts and statistics (regions, settlements, buildings,
  development, defence, research, asset value, total value) and the turn order
  with the active seat highlighted.
- **Economy panel**: production, maintenance, market income, net per cycle,
  projected treasury, and a warning when current holdings cannot sustain
  upkeep (showing the shortfall).

Dialogs: **Building ledger** shows description, current level effects, all
level progression, requirements checklist with current values, cost breakdown,
and the next action (or why it is blocked). **Confirmation** restates costs,
holdings afterward, and re-checks the engine assessment at confirmation time.
**Economic report** appears after the last player ends a turn: per-player
production/maintenance/income, net change, resources before/after, and any
maintenance crisis with liquidated buildings and proceeds. Ending a turn from
settlement management returns to the dashboard showing the incoming ruler (or
the first ruler of the new round after the report).

The layout is three columns on wide windows (≥1120 px) and a scrollable single
column on narrower windows. The game is currently session-only; leaving or
closing the app discards the campaign.

## Localization

- Locale: English (`Locale('en')`), declared through `AppStrings.english` and
  `MaterialApp.locale` / `supportedLocales`.
- Copy lives in `lib/core/localization/app_strings.dart`.
- `flutter_localizations` is not added yet: Material's built-in English
  localizations are sufficient for a single-language app. Adding a second
  language would bring in `flutter_localizations` and resource files.

## Dependencies

- **Runtime:** `flutter` (SDK) only. The template's unused `cupertino_icons`
  dependency was removed.
- **Development:** `flutter_test` (SDK) and `flutter_lints` (lint rules).
- **Assets:** Cinzel and EB Garamond fonts (SIL OFL 1.1).

## Platform notes

| Target | Configuration | Build status on this machine |
| --- | --- | --- |
| Windows (primary) | Runner generated; window title and executable metadata set to "Ashes of the Crown"; default window 1280×720. | **Built:** `flutter build windows --release` succeeds and produces `build\windows\x64\runner\Release\ashes_of_the_crown.exe`. |
| Android | Runner generated; application label "Ashes of the Crown"; application ID `com.ashesofthecrown.ashes_of_the_crown`. | Not built; Windows is the only active development and build target. |
| iOS | Runner generated; display name "Ashes of the Crown"; bundle ID `com.ashesofthecrown.ashesOfTheCrown`. | Not built (requires macOS and Xcode). |

The platform targets are enabled in the installed Flutter SDK by default; no
global `flutter config` changes were required.

## Verification

```powershell
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter build windows --release
```

- `dart format --output=none --set-exit-if-changed .` — clean (144 files checked).
- `flutter analyze` — no issues.
- `flutter test` — all 425 tests pass: app configuration, architecture
  boundaries, main menu behavior, local hot-seat setup/gameplay/dashboard
  flows, lobby domain/controller/widgets, and Milestone 7 LAN coverage
  (message framing fragmentation/combining, protocol version/parsing, full
  lobby/game-state serialization round-trips, loopback TCP host start/stop,
  join/disconnect, capacity, unique factions, readiness, broadcasts, host-only
  and identity/state-replacement security denials, invalid/out-of-turn command
  rejection, session-ended handling, retry after timeout, fake-session widget
  journeys, and networked waiting-for-turn/command tests).
- `flutter build windows --release` — succeeds; output is
  `build\windows\x64\runner\Release\ashes_of_the_crown.exe`.

## Roadmap

1. **Milestone 1 — Foundation & main menu** (complete).
2. **Milestone 2 — Core game foundation** (complete): pure Dart world, factions,
   resources, starting economy, and deterministic game initialization.
3. **Milestone 3 — Player domains & basic economy** (complete): settlements,
   territories, centralized building catalog, validated construction/upgrades
   and ownership changes, domain snapshots/statistics, regional adjacency, and
   the deterministic production/maintenance/market-income cycle.
4. **Milestone 4 — First playable game** (complete): New Game setup wizard,
   per-player management dashboard, engine-validated construction/upgrades with
   confirmation dialogs, deterministic turns/rounds with round-end economic
   cycle and report, maintenance insolvency liquidation, app-level controllers,
   tests, and documentation.
5. **Milestone 5 — Complete local gameplay loop** (complete): end-to-end
   New Game through the next round, 2–8 human hot-seat play, turn/round
   enforcement, accurate economic reports and crisis liquidation, return to
   the dashboard for the incoming ruler, and covering tests.
6. **Milestone 6 — Lobby domain, screens, and hardening** (complete): lobby
   creation, faction/readiness/settings rules, navigation journeys, and
   regression fixes.
7. **Milestone 7 — Player-hosted direct LAN multiplayer** (complete): TCP host
   and client sessions, versioned framing/protocol, authoritative lobby and
   gameplay synchronization, LAN host/join UI, waiting-for-turn handling,
   security validation, tests, and documentation. LAN only; no internet,
   matchmaking, NAT traversal, relay, cloud service, or reconnect.
8. Next, pending approval: AI opponents, save/load, and deeper systems.
   Combat, diplomacy, contracts, loans, advanced markets, research effects,
   faction doctrine effects, settings, and online/internet multiplayer remain
   out of scope.

## Known limitations

- **Local human players only.** The New Game wizard accepts 2–8 human seats on
  one screen in hot-seat order; `PlayerController.ai` exists in the model but
  setup rejects it and no AI acts.
- **No save/load or persistence.** Closing the game, leaving the campaign, or
  restarting discards the session; **Load Game** remains unavailable.
- **Direct LAN multiplayer only.** Local hot-seat and player-hosted LAN play
  over TCP are supported. There is no internet/online play, cloud service,
  matchmaking, invitation code, NAT/STUN/TURN/relay, lobby browser, or
  reconnect/surrender; a mid-game disconnect leaves that ruler in the
  authoritative game state. Networked round-end shows a completion notice
  instead of the economic report dialog. Networking is validated on Windows
  over loopback and the Windows release build; Android/iOS networking has not
  been validated on devices.
- **No combat, diplomacy, espionage, or advanced trading.** Defence, research
  capacity, faction doctrines, difficulty, and regional base yields are stored
  and displayed but have no rule effect yet. Faction balance ratings likewise
  remain descriptive.
- **The only player actions are construct, upgrade, inspect, and end turn.**
  Settlements cannot be founded or moved, and buildings cannot be demolished
  voluntarily (only emergency liquidation during insolvency).
- **Maintenance insolvency always liquidates.** There is no borrowing or
  voluntary sale; liquidation proceeds are fixed at 50% of invested value
  (floored) and the choice of building is deterministic, not player-selected.
- **UI copy and messages** are English only; controller result messages are
  constructed inline in English rather than through `AppStrings`.
- **Undo is not available.** Actions apply immediately after confirmation.
