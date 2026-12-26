import '../diplomacy/diplomatic_relation.dart';
import '../diplomacy/diplomacy_state.dart';
import '../domains/player_domain.dart';
import '../economy/domain_economy.dart';
import '../economy/economic_state.dart';
import '../economy/banking.dart';
import '../economy/contract.dart';
import '../economy/market.dart';
import '../economy/player_trade.dart';
import '../economy/debt_collateral.dart';
import '../economy/economic_events.dart';
import '../internal/equality.dart';
import '../military/military_state.dart';
import '../politics/political_state.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';
import '../world/world.dart';
import 'game_difficulty.dart';
import 'player_state.dart';
import 'territory.dart';

/// Immutable state of a game of Ashes of the Crown.
///
/// The state combines the seeded world, the players in turn order, each
/// player's resources, one [Territory] per region of Aetherion, the current
/// [round], and the index of the [activePlayer]. A territory holds the
/// region's owner and any settlements placed there, so region ownership and
/// settlement placement are always explicit and consistent.
class GameState {
  /// Creates a validated immutable game state.
  ///
  /// [round] starts at 1 and [activePlayerIndex] at 0 (the first player in
  /// turn order). Throws [ArgumentError] when player ids are duplicated, a
  /// region is missing or duplicated, a territory names an unknown owner, a
  /// settlement id is duplicated across the world, [round] is below 1, or
  /// [activePlayerIndex] does not identify a player.
  factory GameState({
    required int seed,
    required GameDifficulty difficulty,
    required World world,
    required List<PlayerState> players,
    required List<Territory> territories,
    int round = 1,
    int activePlayerIndex = 0,
    DiplomacyState? diplomacy,
    MilitaryState? military,
    EconomicState? economicState,
    PoliticalState? politicalState,
  }) {
    final orderedTerritories = _validateTerritories(
      world: world,
      players: players,
      territories: territories,
    );
    if (round < 1) {
      throw ArgumentError.value(round, 'round', 'must be at least 1');
    }
    final maxIndex = players.isEmpty ? 0 : players.length - 1;
    if (activePlayerIndex < 0 || activePlayerIndex > maxIndex) {
      throw ArgumentError.value(
        activePlayerIndex,
        'activePlayerIndex',
        'must identify a player in turn order',
      );
    }
    final initialDiplomacy = diplomacy ?? _initialDiplomacy(players);
    final initialPolitical = politicalState ?? politicalStateInitial(players);
    return GameState._(
      seed: seed,
      difficulty: difficulty,
      world: world,
      players: List.unmodifiable(players),
      territories: List.unmodifiable(orderedTerritories),
      round: round,
      activePlayerIndex: activePlayerIndex,
      diplomacy: initialDiplomacy,
      military: military ?? MilitaryState.empty(),
      economicState: economicState ?? EconomicState(),
      politicalState: initialPolitical,
    );
  }

  /// Creates a neutral [DiplomaticRelation] for every unordered player pair.
  static DiplomacyState _initialDiplomacy(List<PlayerState> players) {
    final relations = <DiplomaticRelation>[];
    for (var i = 0; i < players.length; i++) {
      for (var j = i + 1; j < players.length; j++) {
        final a = players[i];
        final b = players[j];
        final ordered = [a.id, b.id]..sort();
        relations.add(
          DiplomaticRelation(
            playerA: ordered[0],
            playerB: ordered[1],
            state: RelationshipState.neutral,
          ),
        );
      }
    }
    return DiplomacyState(relations: relations);
  }

  GameState._({
    required this.seed,
    required this.difficulty,
    required this.world,
    required this.players,
    required this.territories,
    required this.round,
    required this.activePlayerIndex,
    required this.diplomacy,
    required this.military,
    required this.economicState,
    required this.politicalState,
  }) : _territories = Map.unmodifiable({
         for (final territory in territories) territory.regionId: territory,
       });

  static List<Territory> _validateTerritories({
    required World world,
    required List<PlayerState> players,
    required List<Territory> territories,
  }) {
    final playerIds = <String>{};
    for (final player in players) {
      if (!playerIds.add(player.id)) {
        throw ArgumentError('Duplicate player id "${player.id}".');
      }
    }

    final byRegion = <RegionId, Territory>{};
    for (final territory in territories) {
      world.regionById(territory.regionId);
      if (byRegion.containsKey(territory.regionId)) {
        throw ArgumentError(
          'Duplicate territory for ${territory.regionId.name}.',
        );
      }
      final ownerId = territory.ownerId;
      if (ownerId != null && !playerIds.contains(ownerId)) {
        throw ArgumentError(
          'Territory ${territory.regionId.name} is owned by unknown player '
          '"$ownerId".',
        );
      }
      byRegion[territory.regionId] = territory;
    }

    if (byRegion.length != RegionId.values.length) {
      throw ArgumentError(
        'Expected territories for all ${RegionId.values.length} regions; '
        'received ${byRegion.length}.',
      );
    }

    final settlementIds = <String>{};
    final ordered = <Territory>[];
    for (final regionId in RegionId.values) {
      final territory = byRegion[regionId];
      if (territory == null) {
        throw ArgumentError('Missing territory for ${regionId.name}.');
      }
      for (final settlement in territory.settlements) {
        if (!settlementIds.add(settlement.id)) {
          throw ArgumentError('Duplicate settlement id "${settlement.id}".');
        }
      }
      ordered.add(territory);
    }
    return ordered;
  }

  final int seed;
  final GameDifficulty difficulty;
  final World world;

  /// Players in turn order.
  final List<PlayerState> players;

  /// One territory for every region, in canonical [RegionId] order.
  final List<Territory> territories;

  /// Current round, starting at 1. The round advances after the last player in
  /// turn order ends their turn and the economic cycle has resolved.
  final int round;

  /// Index into [players] of the player whose turn is currently active.
  final int activePlayerIndex;

  /// The authoritative diplomatic state of the game.
  final DiplomacyState diplomacy;

  /// The authoritative military state: armies, locations, wars and sieges.
  final MilitaryState military;

  /// The authoritative advanced economy state: markets, trades, contracts,
  /// banking, debt and economic events.
  final EconomicState economicState;

  /// The authoritative political state: legitimacy, council, claims, proposals,
  /// restoration.
  final PoliticalState politicalState;

  /// Convenience accessors delegating to [economicState].
  MarketState get marketState => economicState.markets;
  TradeState get tradeState => economicState.tradeState;
  ContractState get contractState => economicState.contractState;
  BankingState get bankingState => economicState.bankingState;
  DebtState get debtState => economicState.debtState;
  EconomicEventState get eventState => economicState.eventState;

  final Map<RegionId, Territory> _territories;

  late final Map<RegionId, String?> _regionOwners = Map.unmodifiable({
    for (final territory in territories) territory.regionId: territory.ownerId,
  });

  int get playerCount => players.length;

  /// The player whose turn is currently active.
  ///
  /// Throws [StateError] when the game has no players, which no valid game
  /// created by `GameInitializer` can have.
  PlayerState get activePlayer {
    if (players.isEmpty) {
      throw StateError('A game without players has no active player.');
    }
    return players[activePlayerIndex];
  }

  String get activePlayerId => activePlayer.id;

  /// Whether [playerId] is the active player.
  bool isActivePlayer(String playerId) => activePlayerId == playerId;

  /// Whether the active player is the last player in turn order, so ending
  /// the turn closes the round.
  bool get isLastPlayerOfRound =>
      players.isNotEmpty && activePlayerIndex == players.length - 1;

  /// Owner player id for every region, in canonical region order; `null` means
  /// unclaimed.
  Map<RegionId, String?> get regionOwners => _regionOwners;

  /// Returns the territory of [regionId].
  Territory territoryOf(RegionId regionId) {
    final territory = _territories[regionId];
    if (territory == null) {
      throw ArgumentError.value(regionId, 'regionId', 'Unknown region.');
    }
    return territory;
  }

  /// Returns the id of the player who owns [regionId], or `null` if unclaimed.
  String? ownerIdOf(RegionId regionId) => territoryOf(regionId).ownerId;

  /// Returns the player who owns [regionId], or `null` if unclaimed.
  PlayerState? ownerOf(RegionId regionId) {
    final ownerId = territoryOf(regionId).ownerId;
    if (ownerId == null) return null;
    return playerById(ownerId);
  }

  /// Returns the player with [playerId], or `null` if none exists.
  PlayerState? playerById(String playerId) {
    for (final player in players) {
      if (player.id == playerId) return player;
    }
    return null;
  }

  /// Returns the regions owned by [playerId], in canonical region order.
  List<Region> regionsOwnedBy(String playerId) {
    return [
      for (final region in world.regions)
        if (_regionOwners[region.id] == playerId) region,
    ];
  }

  /// Returns the regions that no player owns, in canonical region order.
  List<Region> get unclaimedRegions {
    return [
      for (final region in world.regions)
        if (_regionOwners[region.id] == null) region,
    ];
  }

  /// All settlements in the world, in canonical region and settlement order.
  List<Settlement> get settlements => [
    for (final territory in territories) ...territory.settlements,
  ];

  /// Returns the settlement with [settlementId], or `null` if absent.
  Settlement? settlementById(String settlementId) {
    for (final territory in territories) {
      final settlement = territory.settlementById(settlementId);
      if (settlement != null) return settlement;
    }
    return null;
  }

  /// Returns settlements in regions owned by [playerId], in canonical order.
  List<Settlement> settlementsOwnedBy(String playerId) {
    return [
      for (final territory in territories)
        if (territory.ownerId == playerId) ...territory.settlements,
    ];
  }

  /// Builds an immutable snapshot of [playerId]'s independent domain.
  ///
  /// Throws [ArgumentError] when [playerId] is not a player in this game.
  PlayerDomain domainOf(String playerId) {
    final player = playerById(playerId);
    if (player == null) {
      throw ArgumentError.value(playerId, 'playerId', 'Unknown player.');
    }
    final regions = regionsOwnedBy(playerId);
    final ownedSettlements = settlementsOwnedBy(playerId);
    final economy = EconomyCalculator.summarize(ownedSettlements);
    final statistics = DomainStatistics.calculate(
      resources: player.resources,
      regions: regions,
      settlements: ownedSettlements,
    );
    return PlayerDomain(
      playerId: playerId,
      resources: player.resources,
      regions: regions,
      settlements: ownedSettlements,
      economy: economy,
      statistics: statistics,
    );
  }

  /// Domain snapshots for every player, in turn order.
  List<PlayerDomain> get domains => [
    for (final player in players) domainOf(player.id),
  ];

  /// Returns a copy with replaced player or territory lists, round, active
  /// player, or diplomatic state.
  GameState copyWith({
    List<PlayerState>? players,
    List<Territory>? territories,
    int? round,
    int? activePlayerIndex,
    DiplomacyState? diplomacy,
    MilitaryState? military,
    EconomicState? economicState,
    MarketState? marketState,
    TradeState? tradeState,
    ContractState? contractState,
    BankingState? bankingState,
    DebtState? debtState,
    EconomicEventState? eventState,
    PoliticalState? politicalState,
  }) {
    final es = economicState ?? this.economicState;
    return GameState(
      seed: seed,
      difficulty: difficulty,
      world: world,
      players: players ?? this.players,
      territories: territories ?? this.territories,
      round: round ?? this.round,
      activePlayerIndex: activePlayerIndex ?? this.activePlayerIndex,
      diplomacy: diplomacy ?? this.diplomacy,
      military: military ?? this.military,
      economicState: EconomicState(
        markets: marketState ?? es.markets,
        tradeState: tradeState ?? es.tradeState,
        contractState: contractState ?? es.contractState,
        bankingState: bankingState ?? es.bankingState,
        debtState: debtState ?? es.debtState,
        eventState: eventState ?? es.eventState,
        reports: es.reports,
      ),
      politicalState: politicalState ?? this.politicalState,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GameState &&
        other.seed == seed &&
        other.difficulty == difficulty &&
        other.world == world &&
        listEquals(other.players, players) &&
        listEquals(other.territories, territories) &&
        other.round == round &&
        other.activePlayerIndex == activePlayerIndex &&
        other.diplomacy == diplomacy &&
        other.military == military &&
        other.economicState == economicState &&
        other.politicalState == politicalState;
  }

  @override
  int get hashCode => Object.hash(
    seed,
    difficulty,
    world,
    Object.hashAll(players),
    Object.hashAll(territories),
    round,
    activePlayerIndex,
    diplomacy,
    military,
    economicState,
    politicalState,
  );

  @override
  String toString() =>
      'GameState(seed: $seed, difficulty: ${difficulty.name}, '
      'players: $playerCount, settlements: ${settlements.length}, '
      'round: $round, activePlayerIndex: $activePlayerIndex, '
      'diplomacy: $diplomacy, economy: $economicState)';
}
