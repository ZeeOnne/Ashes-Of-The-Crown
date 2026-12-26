/// Pure Dart game engine for Ashes of the Crown.
///
/// This layer owns the rules, state, and command resolution of the game. It
/// must never import Flutter, `dart:ui`, `dart:io`, or any other application
/// layer: the same engine runs inside the Flutter app, in plain Dart tests,
/// and - in a future milestone - inside a player-hosted multiplayer session.
///
/// Milestone 4 adds round and active-player tracking, the deterministic turn
/// manager, turn-aware game commands, construction assessments for previews,
/// maintenance-crisis resolution in the economic cycle, and seeded world-seed
/// generation. Player domains, buildings, the catalog, and the basic economic
/// cycle remain unchanged in behaviour.
library;

export 'buildings/building.dart';
export 'buildings/building_catalog.dart';
export 'commands/game_commands.dart';
export 'commands/diplomatic_commands.dart';
export 'diplomacy/diplomatic_event.dart';
export 'diplomacy/diplomatic_relation.dart';
export 'diplomacy/diplomacy_rules.dart';
export 'diplomacy/diplomacy_state.dart';
export 'diplomacy/proposal.dart';
export 'diplomacy/treaty.dart';
export 'domains/player_domain.dart';
export 'economy/domain_economy.dart';
export 'economy/economic_cycle.dart';
export 'economy/economic_rules.dart';
export 'economy/economic_state.dart';
export 'economy/banking.dart';
export 'economy/contract.dart';
export 'economy/debt_collateral.dart';
export 'economy/economic_events.dart';
export 'economy/market.dart';
export 'economy/market_rules.dart';
export 'economy/player_trade.dart';
export 'factions/faction.dart';
export 'factions/faction_catalog.dart';
export 'game/game_configuration.dart';
export 'game/game_difficulty.dart';
export 'game/game_initializer.dart';
export 'game/game_setup_exception.dart';
export 'game/game_setup_validator.dart';
export 'game/game_state.dart';
export 'game/player_profile.dart';
export 'game/player_state.dart';
export 'game/seed_generator.dart';
export 'game/starting_domain.dart';
export 'game/territory.dart';
export 'military/army.dart';
export 'military/army_composition.dart';
export 'military/army_location.dart';
export 'military/military_command.dart';
export 'military/military_inspection.dart';
export 'military/military_rules.dart';
export 'military/military_state.dart';
export 'military/military_unit.dart';
export 'military/siege.dart';
export 'military/tactical_battle.dart';
export 'military/war.dart';
export 'politics/council_of_aetherion.dart' hide listEquals, mapEquals, setEquals, listEqualsAny, listEqualsCouncil;
export 'politics/crown_claim.dart';
export 'politics/legitimacy.dart';
export 'politics/political_commands.dart';
export 'politics/political_event.dart';
export 'politics/political_profile.dart';
export 'politics/political_proposal.dart';
export 'politics/political_rules.dart';
export 'politics/political_state.dart';
export 'random/seeded_random.dart';
export 'resources/resource_inventory.dart';
export 'resources/resource_type.dart';
export 'resources/starting_economy.dart';
export 'rules/construction_rules.dart';
export 'rules/ownership_rules.dart';
export 'settlements/settlement.dart';
export 'turns/turn_manager.dart';
export 'world/region.dart';
export 'world/region_adjacency.dart';
export 'world/world.dart';
export 'world/world_generator.dart';
export 'multiplayer/lobby.dart';
export 'multiplayer/lobby_error.dart';
export 'multiplayer/lobby_player.dart';
export 'multiplayer/lobby_settings.dart';
export 'multiplayer/lobby_state.dart';
export 'multiplayer/lobby_status.dart';
export 'multiplayer/lobby_validation_result.dart';
export 'multiplayer/hosted_game_session.dart';
export 'multiplayer/invitation_code.dart';
export 'multiplayer/networking_contracts.dart';
export 'multiplayer/online_models.dart';
export 'multiplayer/online_multiplayer_contracts.dart';
