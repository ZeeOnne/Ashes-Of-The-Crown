import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../game_engine/game_engine.dart';

/// One player's economic result, resolved with display names for the UI.
@immutable
class PlayerEconomySummary {
  const PlayerEconomySummary({
    required this.playerId,
    required this.playerName,
    required this.factionName,
    required this.report,
  });

  final String playerId;
  final String playerName;
  final String factionName;
  final EconomicCycleReport report;
}

/// View-ready summary of a completed round's economic cycle.
@immutable
class RoundSummary {
  const RoundSummary({
    required this.completedRound,
    required this.nextRound,
    required this.nextPlayerId,
    required this.nextPlayerName,
    required this.players,
  });

  /// The round that just ended.
  final int completedRound;

  /// The round that has begun.
  final int nextRound;

  final String nextPlayerId;
  final String nextPlayerName;

  /// Per-player reports in turn order.
  final List<PlayerEconomySummary> players;

  bool get hasMaintenanceCrisis =>
      players.any((player) => player.report.hadMaintenanceCrisis);
}

/// Outcome of a gameplay command sent through [GameController].
@immutable
class GameCommandResult {
  const GameCommandResult._({
    required this.succeeded,
    required this.message,
    this.constructionError,
    this.commandError,
    this.diplomacyError,
    this.militaryError,
    this.politicalError,
    this.marketError,
    this.tradeError,
    this.contractError,
    this.bankingError,
    this.debtError,
    this.roundSummary,
  });

  factory GameCommandResult.success(String message, {RoundSummary? summary}) {
    return GameCommandResult._(
      succeeded: true,
      message: message,
      roundSummary: summary,
    );
  }

  factory GameCommandResult.failure(
    String message, {
    ConstructionError? constructionError,
    GameCommandError? commandError,
    DiplomacyError? diplomacyError,
    MilitaryError? militaryError,
    PoliticalError? politicalError,
    MarketError? marketError,
    TradeError? tradeError,
    ContractError? contractError,
    BankingError? bankingError,
    DebtError? debtError,
  }) {
    return GameCommandResult._(
      succeeded: false,
      message: message,
      constructionError: constructionError,
      commandError: commandError,
      diplomacyError: diplomacyError,
      militaryError: militaryError,
      politicalError: politicalError,
      marketError: marketError,
      tradeError: tradeError,
      contractError: contractError,
      bankingError: bankingError,
      debtError: debtError,
    );
  }

  final bool succeeded;

  /// Human-readable outcome, suitable for a notice.
  final String message;

  /// Set when the engine rejected the action as an illegal construction.
  final ConstructionError? constructionError;

  /// Set when the acting player was not allowed to issue the command.
  final GameCommandError? commandError;

  /// Set when the engine rejected the action as an illegal diplomatic action.
  final DiplomacyError? diplomacyError;
  final MilitaryError? militaryError;

  /// Set when the engine rejected the action as an illegal political action.
  final PoliticalError? politicalError;

  /// Set when the engine rejected an economic action (market, trade,
  /// contract, banking or debt).
  final MarketError? marketError;
  final TradeError? tradeError;
  final ContractError? contractError;
  final BankingError? bankingError;
  final DebtError? debtError;

  /// Set when ending a turn closed the round and resolved the economy.
  final RoundSummary? roundSummary;
}

/// Application-level controller for one game session.
///
/// The controller owns the current immutable [GameState] and is the only place
/// the UI sends gameplay actions. For local hot-seat play every action goes
/// through [GameCommands] directly, which enforce turn ownership and delegate
/// all rules to `game_engine`. In network mode the controller instead sends
/// the command to the authoritative host (or, on the host, through the hosted
/// session) and adopts the authoritative [GameState] broadcast back from it.
/// Rejected actions leave [state] untouched and return a failure result with
/// the explanation.
class GameController extends ChangeNotifier {
  GameController(GameState initialState)
    : _state = initialState,
      localPlayerId = null,
      submitCommand = null,
      shutdown = null,
      _eventSubscription = null;

  /// Creates a network-backed controller for one participant.
  ///
  /// Every action submitted through the async command methods is forwarded to
  /// [_submitCommand] (the host session or the client connection). Only
  /// authoritative [GameUpdatedEvent] snapshots replace [state]; the client
  /// never mutates game state locally.
  GameController.networked({
    required GameState initialState,
    required this.localPlayerId,
    required Stream<MultiplayerEvent> events,
    required this.submitCommand,
    this.shutdown,
  }) : _state = initialState,
       _eventSubscription = null {
    _eventSubscription = events.listen(_handleNetworkEvent);
  }

  GameState _state;
  final String? localPlayerId;
  final Future<MultiplayerOperationResult> Function(GameCommandRequest)?
  submitCommand;
  final Future<void> Function()? shutdown;
  StreamSubscription<MultiplayerEvent>? _eventSubscription;

  GameCommandResult? _lastResult;
  RoundSummary? _lastRoundSummary;
  String? _sessionEndedMessage;
  String? _networkError;
  bool _submitting = false;
  bool _disposed = false;

  /// The current immutable game state.
  GameState get state => _state;

  /// Current round number.
  int get round => _state.round;

  /// The player whose turn is active.
  PlayerState get activePlayer => _state.activePlayer;

  /// Domain snapshot of the active player.
  PlayerDomain get activeDomain => _state.domainOf(activePlayer.id);

  /// Whether this controller is backed by a networked session.
  Future<GameCommandResult> militaryCommandAsync({
    required String playerId,
    required Map<String, Object?> data,
  }) async {
    if (!isNetworked) return militaryCommand(playerId: playerId, data: data);
    final submit = submitCommand;
    if (submit == null) {
      return _fail('This game session cannot submit commands.');
    }
    final request = GameCommandRequest.military(
      kind: GameCommandKind.military,
      data: data,
    );
    final result = await submit(request);
    if (result.accepted) {
      return _succeed(result.message ?? 'Military command executed.');
    }
    return _fail(result.message ?? 'Military command rejected.');
  }

  bool get isNetworked => localPlayerId != null;

  /// The local player on this device (active player in local hot-seat mode).
  String get controlledPlayerId => localPlayerId ?? _state.activePlayerId;

  /// The local player's profile.
  PlayerState get controlledPlayer =>
      _state.playerById(controlledPlayerId) ?? _state.activePlayer;

  /// The local player's domain snapshot.
  PlayerDomain get controlledDomain => _state.domainOf(controlledPlayerId);

  /// Whether the local player may act right now.
  bool get isMyTurn =>
      !isNetworked || _state.activePlayerId == controlledPlayerId;

  /// Whether a network command is in flight.
  bool get isSubmitting => _submitting;

  /// Message explaining that the networked session ended, if it did.
  String? get sessionEndedMessage => _sessionEndedMessage;

  /// Most recent connection-level error notice, if any.
  String? get networkError => _networkError;

  /// Result of the most recent command, or `null` before any command.
  GameCommandResult? get lastResult => _lastResult;

  /// Summary of the most recently completed round, if any.
  RoundSummary? get lastRoundSummary => _lastRoundSummary;

  /// Constructs a level-1 [type] building in [settlementId] for [playerId].
  GameCommandResult constructBuilding({
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    try {
      final updated = GameCommands.constructBuilding(
        _state,
        playerId: playerId,
        settlementId: settlementId,
        type: type,
      );
      _state = updated;
      final settlement = _state.settlementById(settlementId);
      final name = BuildingCatalog.byType(type).name;
      return _succeed(
        settlement == null
            ? '$name constructed.'
            : '$name constructed in ${settlement.name}.',
      );
    } on ConstructionException catch (error) {
      return _fail(error.message, constructionError: error.error);
    } on GameCommandException catch (error) {
      return _fail(error.message, commandError: error.error);
    }
  }

  /// Upgrades the existing [type] building in [settlementId] for [playerId].
  GameCommandResult upgradeBuilding({
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    try {
      final updated = GameCommands.upgradeBuilding(
        _state,
        playerId: playerId,
        settlementId: settlementId,
        type: type,
      );
      _state = updated;
      final settlement = _state.settlementById(settlementId);
      final name = BuildingCatalog.byType(type).name;
      final level = settlement?.levelOf(type) ?? 0;
      return _succeed(
        settlement == null
            ? '$name upgraded to level $level.'
            : '$name upgraded to level $level in ${settlement.name}.',
      );
    } on ConstructionException catch (error) {
      return _fail(error.message, constructionError: error.error);
    } on GameCommandException catch (error) {
      return _fail(error.message, commandError: error.error);
    }
  }

  GameCommandResult militaryCommand({
    required String playerId,
    required Map<String, Object?> data,
  }) {
    try {
      final result = MilitaryRulesDispatch.applyCommand(_state, playerId, data);
      _state = result;
      notifyListeners();
      return _succeed('Military command executed.');
    } on MilitaryCommandException catch (error) {
      return _fail(error.message, militaryError: error.error);
    }
  }

  /// Ends [playerId]'s turn.
  ///
  /// Ending the final player's turn resolves the economic cycle for every
  /// player, advances the round, and returns to the first player in turn
  /// order. The outcome carries a [RoundSummary] in that case.
  GameCommandResult endTurn({required String playerId}) {
    try {
      final result = GameCommands.endTurn(_state, playerId: playerId);
      _state = result.state;
      RoundSummary? summary;
      final cycle = result.cycleResult;
      if (result.roundAdvanced && cycle != null) {
        summary = _buildRoundSummary(
          completedRound: result.completedRound,
          cycle: cycle,
        );
        _lastRoundSummary = summary;
        return _succeed(
          'Round ${result.completedRound} is complete. '
          'Round ${result.state.round} begins with '
          '${result.state.activePlayer.displayName}.',
          summary: summary,
        );
      }
      final next = _state.activePlayer;
      return _succeed(
        'Turn ended. ${next.displayName} of ${next.faction.name} is now '
        'active.',
      );
    } on GameCommandException catch (error) {
      return _fail(error.message, commandError: error.error);
    }
  }

  /// Sends a diplomatic proposal from [playerId] (the active player) to
  /// [targetPlayerId].
  GameCommandResult offerProposal({
    required String playerId,
    required String targetPlayerId,
    required AgreementType agreementType,
    required TreatyTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) {
    try {
      final updated = DiplomaticCommands.propose(
        state: _state,
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        agreementType: agreementType,
        terms: terms,
        createdTurn: createdTurn,
        expirationTurn: expirationTurn,
      );
      _state = updated;
      return _succeed(
        'Proposal sent to ${_state.playerById(targetPlayerId)?.displayName ?? targetPlayerId}.',
      );
    } on DiplomacyException catch (error) {
      return _fail(error.message, diplomacyError: error.error);
    }
  }

  /// Accepts [proposalId] on behalf of [playerId], who must be the receiver.
  GameCommandResult acceptProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = DiplomaticCommands.acceptProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Proposal accepted.');
    } on DiplomacyException catch (error) {
      return _fail(error.message, diplomacyError: error.error);
    }
  }

  /// Rejects [proposalId] on behalf of [playerId], who must be the receiver.
  GameCommandResult rejectProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = DiplomaticCommands.rejectProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Proposal rejected.');
    } on DiplomacyException catch (error) {
      return _fail(error.message, diplomacyError: error.error);
    }
  }

  /// Withdraws [proposalId] on behalf of [playerId], who must be the proposer.
  GameCommandResult withdrawProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = DiplomaticCommands.withdrawProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Proposal withdrawn.');
    } on DiplomacyException catch (error) {
      return _fail(error.message, diplomacyError: error.error);
    }
  }

  /// Terminates [treatyId] on behalf of [playerId], who must be a signatory.
  GameCommandResult terminateTreaty({
    required String playerId,
    required String treatyId,
    required int currentTurn,
  }) {
    try {
      final updated = DiplomaticCommands.terminateTreaty(
        state: _state,
        playerId: playerId,
        treatyId: treatyId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Treaty terminated.');
    } on DiplomacyException catch (error) {
      return _fail(error.message, diplomacyError: error.error);
    }
  }

  // ---------------------------------------------------------------------
  // Political commands (Milestone 14)
  // ---------------------------------------------------------------------

  /// Establishes a Crown claim for [playerId] on [claimType] grounds.
  ///
  /// Local hot-seat: applies through [PoliticalCommands] and updates the state
  /// synchronously. Networked: [establishClaimAsync] submits to the host.
  GameCommandResult establishClaim({
    required String playerId,
    required ClaimType claimType,
  }) {
    try {
      final updated = PoliticalCommands.establishClaim(
        state: _state,
        playerId: playerId,
        claimType: claimType,
        turn: _state.round,
      );
      _state = updated;
      final claim = updated.politicalState.activeClaimFor(playerId)!;
      return _succeed(
        '${_displayName(playerId)} established a '
        '${_claimTypeName(claim.claimType)} claim to the Crown.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Strengthens [playerId]'s active claim by five strength points.
  GameCommandResult strengthenClaim({required String playerId}) {
    try {
      final updated = PoliticalCommands.strengthenClaim(
        state: _state,
        playerId: playerId,
        turn: _state.round,
      );
      _state = updated;
      final claim = updated.politicalState.activeClaimFor(playerId)!;
      return _succeed(
        '${_displayName(playerId)} strengthened their claim to '
        '${claim.effectiveStrength} strength.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Challenges [claimId] on behalf of [playerId].
  GameCommandResult challengeClaim({
    required String playerId,
    required String claimId,
  }) {
    try {
      final updated = PoliticalCommands.challengeClaim(
        state: _state,
        challengerId: playerId,
        claimId: claimId,
        turn: _state.round,
      );
      _state = updated;
      return _succeed('${_displayName(playerId)} challenged claim "$claimId".');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Withdraws [playerId]'s active claim.
  GameCommandResult withdrawClaim({required String playerId}) {
    try {
      final updated = PoliticalCommands.withdrawClaim(
        state: _state,
        playerId: playerId,
        turn: _state.round,
      );
      _state = updated;
      return _succeed('${_displayName(playerId)} withdrew their claim.');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Grants diplomatic recognition of [targetPlayerId] by [playerId].
  GameCommandResult requestRecognition({
    required String playerId,
    required String targetPlayerId,
  }) {
    try {
      final updated = PoliticalCommands.grantRecognition(
        state: _state,
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        turn: _state.round,
      );
      _state = updated;
      return _succeed(
        '${_displayName(playerId)} recognized '
        '${_displayName(targetPlayerId)} as a claimant.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Negotiates with council [estateId] on behalf of [playerId].
  GameCommandResult negotiateCouncilEstate({
    required String playerId,
    required EstateId estateId,
    required String concession,
  }) {
    try {
      final updated = PoliticalCommands.negotiateWithEstate(
        state: _state,
        playerId: playerId,
        estateId: estateId,
        concession: concession,
        turn: _state.round,
      );
      _state = updated;
      return _succeed(
        '${_displayName(playerId)} negotiated with '
        '${estateDisplayName(estateId)}.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Creates a typed political proposal from [playerId] to [targetPlayerId].
  ///
  /// Only the fields relevant to [proposalType] are used; the shared builder
  /// rejects mismatched or missing intentions before any state changes.
  GameCommandResult createPoliticalProposal({
    required String playerId,
    required String targetPlayerId,
    required PoliticalProposalType proposalType,
    int? influenceOffered,
    EstateId? estateId,
    String? concession,
    int? influenceGranted,
    String? commitment,
    String? supportingClaimantId,
    String? yieldingClaimantId,
    String? terms,
    String? settlement,
    int? expirationTurn,
  }) {
    try {
      final proposalTerms = _buildProposalTerms(
        type: proposalType,
        proposerId: playerId,
        receiverId: targetPlayerId,
        influenceOffered: influenceOffered,
        estateId: estateId,
        concession: concession,
        influenceGranted: influenceGranted,
        commitment: commitment,
        supportingClaimantId: supportingClaimantId,
        yieldingClaimantId: yieldingClaimantId,
        terms: terms,
        settlement: settlement,
      );
      final updated = PoliticalCommands.createProposal(
        state: _state,
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        type: proposalType,
        terms: proposalTerms,
        createdTurn: _state.round,
        expirationTurn: expirationTurn,
      );
      _state = updated;
      return _succeed(
        'Political proposal sent to '
        '${_displayName(targetPlayerId)}.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Proposes a succession agreement from [playerId] to [targetPlayerId].
  ///
  /// [supportingClaimantId] and [yieldingClaimantId] must be the two parties
  /// to the agreement. The shared builder rejects other participants.
  GameCommandResult proposeSuccessionAgreement({
    required String playerId,
    required String targetPlayerId,
    required String supportingClaimantId,
    required String yieldingClaimantId,
    required String terms,
    int? expirationTurn,
  }) {
    return createPoliticalProposal(
      playerId: playerId,
      targetPlayerId: targetPlayerId,
      proposalType: PoliticalProposalType.successionAgreement,
      supportingClaimantId: supportingClaimantId,
      yieldingClaimantId: yieldingClaimantId,
      terms: terms,
      expirationTurn: expirationTurn,
    );
  }

  /// Accepts [proposalId] on behalf of [playerId], who must be the receiver.
  GameCommandResult acceptPoliticalProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = PoliticalCommands.acceptProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Political proposal accepted.');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Rejects [proposalId] on behalf of [playerId], who must be the receiver.
  GameCommandResult rejectPoliticalProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = PoliticalCommands.rejectProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Political proposal rejected.');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Withdraws [proposalId] on behalf of [playerId], who must be the proposer.
  GameCommandResult withdrawPoliticalProposal({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      final updated = PoliticalCommands.withdrawProposal(
        state: _state,
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Political proposal withdrawn.');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Endorses the claimant who owns [claimId] on behalf of [playerId].
  GameCommandResult endorseClaimant({
    required String playerId,
    required String claimId,
  }) {
    try {
      final updated = PoliticalCommands.supportClaimant(
        state: _state,
        supporterId: playerId,
        claimId: claimId,
        turn: _state.round,
      );
      _state = updated;
      return _succeed('Claimant endorsed.');
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  /// Begins the Restoration of the Crown for [playerId].
  GameCommandResult attemptRestoration({required String playerId}) {
    try {
      final updated = PoliticalCommands.beginRestoration(
        state: _state,
        playerId: playerId,
        turn: _state.round,
      );
      _state = updated;
      return _succeed(
        'Restoration of the Crown begun for ${_displayName(playerId)}.',
      );
    } on PoliticalException catch (error) {
      return _fail(error.message, politicalError: error.error);
    }
  }

  PoliticalProposalTerms _buildProposalTerms({
    required PoliticalProposalType type,
    required String proposerId,
    required String receiverId,
    int? influenceOffered,
    EstateId? estateId,
    String? concession,
    int? influenceGranted,
    String? commitment,
    String? supportingClaimantId,
    String? yieldingClaimantId,
    String? terms,
    String? settlement,
  }) {
    return PoliticalCommands.buildProposalTerms(
      type: type,
      proposerId: proposerId,
      receiverId: receiverId,
      influenceOffered: influenceOffered,
      estateId: estateId,
      concession: concession,
      influenceGranted: influenceGranted,
      commitment: commitment,
      supportingClaimantId: supportingClaimantId,
      yieldingClaimantId: yieldingClaimantId,
      terms: terms,
      settlement: settlement,
    );
  }

  // ---------------------------------------------------------------------
  // Advanced economy commands (Milestone 13)

  GameCommandResult marketBuy({
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) {
    try {
      final updated = MarketRules.buyFromMarket(
        state: _state,
        playerId: playerId,
        marketId: marketId,
        resource: resource,
        quantity: quantity,
        turn: _state.round,
      );
      _state = updated;
      return _succeed(
        'Bought $quantity ${resource.displayName} from the market.',
      );
    } on MarketException catch (error) {
      return _fail(error.message, marketError: error.error);
    }
  }

  GameCommandResult marketSell({
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) {
    try {
      final updated = MarketRules.sellToMarket(
        state: _state,
        playerId: playerId,
        marketId: marketId,
        resource: resource,
        quantity: quantity,
        turn: _state.round,
      );
      _state = updated;
      return _succeed('Sold $quantity ${resource.displayName} to the market.');
    } on MarketException catch (error) {
      return _fail(error.message, marketError: error.error);
    }
  }

  GameCommandResult createTradeOffer({
    required String playerId,
    required String targetPlayerId,
    required ResourceType offeredResource,
    required int offeredQuantity,
    ResourceType? requestedResource,
    int? requestedQuantity,
    int pricePerUnit = 0,
    required int expirationTurn,
  }) {
    try {
      final offered = ResourceInventory.fromMap(
        {for (final t in ResourceType.values) t: 0}
          ..[offeredResource] = offeredQuantity,
      );
      final requested = requestedResource == null || requestedQuantity == null
          ? ResourceInventory.fromMap(
              {for (final t in ResourceType.values) t: 0}
                ..[ResourceType.crown] = pricePerUnit * offeredQuantity,
            )
          : ResourceInventory.fromMap(
              {for (final t in ResourceType.values) t: 0}
                ..[requestedResource] = requestedQuantity,
            );
      final updated = TradeRules.createOffer(
        state: _state,
        offererId: playerId,
        receiverId: targetPlayerId,
        offered: offered,
        requested: requested,
        pricePerUnit: pricePerUnit,
        createdTurn: _state.round,
        expirationTurn: expirationTurn,
      );
      _state = updated;
      return _succeed(
        'Trade offer sent to ${_state.playerById(targetPlayerId)?.displayName ?? targetPlayerId}.',
      );
    } on TradeException catch (error) {
      return _fail(error.message, tradeError: error.error);
    }
  }

  GameCommandResult acceptTradeOffer({
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) {
    try {
      final updated = TradeRules.acceptOffer(
        state: _state,
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Trade offer accepted.');
    } on TradeException catch (error) {
      return _fail(error.message, tradeError: error.error);
    }
  }

  GameCommandResult rejectTradeOffer({
    required String playerId,
    required String offerId,
    required int currentTurn,
    String? reason,
  }) {
    try {
      final updated = TradeRules.rejectOffer(
        state: _state,
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
        reason: reason,
      );
      _state = updated;
      return _succeed('Trade offer rejected.');
    } on TradeException catch (error) {
      return _fail(error.message, tradeError: error.error);
    }
  }

  GameCommandResult cancelTradeOffer({
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) {
    try {
      final updated = TradeRules.cancelOffer(
        state: _state,
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Trade offer cancelled.');
    } on TradeException catch (error) {
      return _fail(error.message, tradeError: error.error);
    }
  }

  GameCommandResult createContract({
    required String playerId,
    required String targetPlayerId,
    required ResourceType resource,
    required int quantity,
    required int pricePerUnit,
    required int frequencyTurns,
    required int durationTurns,
    required int penaltyCrowns,
    required bool obligor,
  }) {
    try {
      final terms = ContractTerms(
        resource: resource,
        quantity: quantity,
        pricePerUnit: pricePerUnit,
        frequencyTurns: frequencyTurns,
        durationTurns: durationTurns,
        obligedParty: obligor ? ObligationParty.partyA : ObligationParty.partyB,
        penaltyCrowns: penaltyCrowns,
      );
      final updated = ContractRules.createContract(
        state: _state,
        partyA: playerId,
        partyB: targetPlayerId,
        type: ContractType.fixedPriceTrade,
        terms: terms,
        createdTurn: _state.round,
        startTurn: _state.round,
        durationTurns: durationTurns,
      );
      _state = updated;
      return _succeed(
        'Commercial contract created with '
        '${_state.playerById(targetPlayerId)?.displayName ?? targetPlayerId}.',
      );
    } on ContractException catch (error) {
      return _fail(error.message, contractError: error.error);
    }
  }

  GameCommandResult terminateContract({
    required String playerId,
    required String contractId,
    required int currentTurn,
  }) {
    try {
      final updated = ContractRules.terminate(
        state: _state,
        playerId: playerId,
        contractId: contractId,
        currentTurn: currentTurn,
      );
      _state = updated;
      return _succeed('Contract terminated.');
    } on ContractException catch (error) {
      return _fail(error.message, contractError: error.error);
    }
  }

  GameCommandResult deposit({required String playerId, required int amount}) {
    try {
      final updated = BankingRules.deposit(
        state: _state,
        playerId: playerId,
        amount: amount,
        turn: _state.round,
      );
      _state = updated;
      return _succeed('Deposited $amount CR to the bank.');
    } on BankingException catch (error) {
      return _fail(error.message, bankingError: error.error);
    }
  }

  GameCommandResult withdraw({required String playerId, required int amount}) {
    try {
      final updated = BankingRules.withdraw(
        state: _state,
        playerId: playerId,
        amount: amount,
      );
      _state = updated;
      return _succeed('Withdrew $amount CR from the bank.');
    } on BankingException catch (error) {
      return _fail(error.message, bankingError: error.error);
    }
  }

  GameCommandResult createLoan({
    required String playerId,
    required String lenderId,
    required int principal,
    required int interestRateBasisPoints,
    required int dueTurn,
  }) {
    try {
      final updated = BankingRules.createLoan(
        state: _state,
        lenderId: lenderId,
        borrowerId: playerId,
        principal: principal,
        interestRateBasisPoints: interestRateBasisPoints,
        creationTurn: _state.round,
        dueTurn: dueTurn,
      );
      _state = updated;
      return _succeed(
        'Loan of $principal CR received from '
        '${_state.playerById(lenderId)?.displayName ?? lenderId}.',
      );
    } on BankingException catch (error) {
      return _fail(error.message, bankingError: error.error);
    }
  }

  GameCommandResult repayLoan({
    required String playerId,
    required String loanId,
    required int amount,
    required int turn,
  }) {
    try {
      final updated = BankingRules.repay(
        state: _state,
        borrowerId: playerId,
        loanId: loanId,
        amount: amount,
        turn: turn,
      );
      _state = updated;
      return _succeed('Repaid $amount CR on loan $loanId.');
    } on BankingException catch (error) {
      return _fail(error.message, bankingError: error.error);
    }
  }

  GameCommandResult restructureLoan({
    required String playerId,
    required String loanId,
    required int turn,
  }) {
    try {
      final loan = _state.bankingState.loans.firstWhere(
        (l) => l.id == loanId,
        orElse: () => throw const BankingException(
          BankingError.unknownLoan,
          'Unknown loan.',
        ),
      );
      final updated = BankingRules.restructure(
        state: _state,
        playerId: playerId,
        loanId: loanId,
        terms: LoanTerms(
          newBalance: loan.remainingBalance,
          newInterestRateBasisPoints: loan.interestRateBasisPoints,
          newSchedule: Map<int, int>.of(loan.schedule),
        ),
        turn: turn,
      );
      _state = updated;
      return _succeed('Loan $loanId restructured.');
    } on BankingException catch (error) {
      return _fail(error.message, bankingError: error.error);
    }
  }

  GameCommandResult pledgeCollateral({
    required String playerId,
    required String loanId,
    required String collateralId,
    required CollateralType type,
    required int collateralValue,
    required int securedAmount,
    required int createdTurn,
  }) {
    try {
      final updated = DebtRules.pledgeCollateral(
        state: _state,
        playerId: playerId,
        loanId: loanId,
        type: type,
        collateralId: collateralId,
        collateralValue: collateralValue,
        securedAmount: securedAmount,
        createdTurn: createdTurn,
      );
      _state = updated;
      return _succeed('Collateral pledged to secure loan $loanId.');
    } on DebtException catch (error) {
      return _fail(error.message, debtError: error.error);
    }
  }

  GameCommandResult releaseCollateral({
    required String playerId,
    required String agreementId,
    required int turn,
  }) {
    try {
      final updated = DebtRules.releaseCollateral(
        state: _state,
        playerId: playerId,
        agreementId: agreementId,
        turn: turn,
      );
      _state = updated;
      return _succeed('Collateral released.');
    } on DebtException catch (error) {
      return _fail(error.message, debtError: error.error);
    }
  }

  // ---------------------------------------------------------------------
  // Networked command submission

  /// Constructs a building through the local engine (hot-seat) or the
  /// authoritative host (network mode).
  Future<GameCommandResult> constructBuildingAsync({
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) async {
    if (!isNetworked) {
      return constructBuilding(
        playerId: playerId,
        settlementId: settlementId,
        type: type,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.constructBuilding(
        settlementId: settlementId,
        buildingType: type,
      ),
    );
  }

  /// Upgrades a building through the local engine or the authoritative host.
  Future<GameCommandResult> upgradeBuildingAsync({
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) async {
    if (!isNetworked) {
      return upgradeBuilding(
        playerId: playerId,
        settlementId: settlementId,
        type: type,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.upgradeBuilding(
        settlementId: settlementId,
        buildingType: type,
      ),
    );
  }

  /// Ends the local player's turn through the local engine or the host.
  Future<GameCommandResult> endTurnAsync({required String playerId}) async {
    if (!isNetworked) return endTurn(playerId: playerId);
    if (playerId != controlledPlayerId) {
      return _fail('You can only end your own turn.');
    }
    return _submitNetwork(const GameCommandRequest.endTurn());
  }

  /// Sends a diplomatic proposal through the local engine (hot-seat) or the
  /// authoritative host (network mode).
  Future<GameCommandResult> offerProposalAsync({
    required String playerId,
    required String targetPlayerId,
    required AgreementType agreementType,
    required TreatyTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) async {
    if (!isNetworked) {
      return offerProposal(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        agreementType: agreementType,
        terms: terms,
        createdTurn: createdTurn,
        expirationTurn: expirationTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.offerProposal(
        targetPlayerId: targetPlayerId,
        agreementType: agreementType,
        durationTurns: _durationOf(terms),
        resource: _resourceOf(terms),
        quantity: _quantityOf(terms),
      ),
    );
  }

  /// Accepts [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> acceptProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return acceptProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.acceptProposal(proposalId: proposalId),
    );
  }

  /// Rejects [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> rejectProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return rejectProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.rejectProposal(proposalId: proposalId),
    );
  }

  /// Withdraws [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> withdrawProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return withdrawProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.withdrawProposal(proposalId: proposalId),
    );
  }

  /// Terminates [treatyId] through the local engine or the authoritative host.
  Future<GameCommandResult> terminateTreatyAsync({
    required String playerId,
    required String treatyId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return terminateTreaty(
        playerId: playerId,
        treatyId: treatyId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.terminateTreaty(treatyId: treatyId),
    );
  }

  Future<GameCommandResult> marketBuyAsync({
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) async {
    if (!isNetworked) {
      return marketBuy(
        playerId: playerId,
        marketId: marketId,
        resource: resource,
        quantity: quantity,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.marketBuy(
        marketId: marketId,
        resource: resource,
        quantity: quantity,
      ),
    );
  }

  Future<GameCommandResult> marketSellAsync({
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) async {
    if (!isNetworked) {
      return marketSell(
        playerId: playerId,
        marketId: marketId,
        resource: resource,
        quantity: quantity,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.marketSell(
        marketId: marketId,
        resource: resource,
        quantity: quantity,
      ),
    );
  }

  Future<GameCommandResult> createTradeOfferAsync({
    required String playerId,
    required String targetPlayerId,
    required ResourceType offeredResource,
    required int offeredQuantity,
    ResourceType? requestedResource,
    int? requestedQuantity,
    int pricePerUnit = 0,
    required int expirationTurn,
  }) async {
    if (!isNetworked) {
      return createTradeOffer(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        offeredResource: offeredResource,
        offeredQuantity: offeredQuantity,
        requestedResource: requestedResource,
        requestedQuantity: requestedQuantity,
        pricePerUnit: pricePerUnit,
        expirationTurn: expirationTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.createTradeOffer(
        targetPlayerId: targetPlayerId,
        offeredResource: offeredResource,
        offeredQuantity: offeredQuantity,
        requestedResource: requestedResource,
        requestedQuantity: requestedQuantity,
        pricePerUnit: pricePerUnit,
        expirationTurn: expirationTurn,
      ),
    );
  }

  Future<GameCommandResult> acceptTradeOfferAsync({
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return acceptTradeOffer(
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.acceptTradeOffer(offerId: offerId),
    );
  }

  Future<GameCommandResult> rejectTradeOfferAsync({
    required String playerId,
    required String offerId,
    required int currentTurn,
    String? reason,
  }) async {
    if (!isNetworked) {
      return rejectTradeOffer(
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
        reason: reason,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.rejectTradeOffer(offerId: offerId),
    );
  }

  Future<GameCommandResult> cancelTradeOfferAsync({
    required String playerId,
    required String offerId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return cancelTradeOffer(
        playerId: playerId,
        offerId: offerId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.cancelTradeOffer(offerId: offerId),
    );
  }

  Future<GameCommandResult> createContractAsync({
    required String playerId,
    required String targetPlayerId,
    required ResourceType resource,
    required int quantity,
    required int pricePerUnit,
    required int frequencyTurns,
    required int durationTurns,
    required int penaltyCrowns,
    required bool obligor,
  }) async {
    if (!isNetworked) {
      return createContract(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        resource: resource,
        quantity: quantity,
        pricePerUnit: pricePerUnit,
        frequencyTurns: frequencyTurns,
        durationTurns: durationTurns,
        penaltyCrowns: penaltyCrowns,
        obligor: obligor,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.createContract(
        targetPlayerId: targetPlayerId,
        resource: resource,
        quantity: quantity,
        pricePerUnit: pricePerUnit,
        frequencyTurns: frequencyTurns,
        durationTurns: durationTurns,
        penaltyCrowns: penaltyCrowns,
        obligor: obligor,
      ),
    );
  }

  Future<GameCommandResult> terminateContractAsync({
    required String playerId,
    required String contractId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return terminateContract(
        playerId: playerId,
        contractId: contractId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.terminateContract(contractId: contractId),
    );
  }

  Future<GameCommandResult> depositAsync({
    required String playerId,
    required int amount,
  }) async {
    if (!isNetworked) {
      return deposit(playerId: playerId, amount: amount);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.deposit(amount: amount));
  }

  Future<GameCommandResult> withdrawAsync({
    required String playerId,
    required int amount,
  }) async {
    if (!isNetworked) {
      return withdraw(playerId: playerId, amount: amount);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.withdraw(amount: amount));
  }

  Future<GameCommandResult> createLoanAsync({
    required String playerId,
    required String lenderId,
    required int principal,
    required int interestRateBasisPoints,
    required int dueTurn,
  }) async {
    if (!isNetworked) {
      return createLoan(
        playerId: playerId,
        lenderId: lenderId,
        principal: principal,
        interestRateBasisPoints: interestRateBasisPoints,
        dueTurn: dueTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.createLoan(
        targetPlayerId: lenderId,
        amount: principal,
        interestRateBasisPoints: interestRateBasisPoints,
        dueTurn: dueTurn,
      ),
    );
  }

  Future<GameCommandResult> repayLoanAsync({
    required String playerId,
    required String loanId,
    required int amount,
    required int turn,
  }) async {
    if (!isNetworked) {
      return repayLoan(
        playerId: playerId,
        loanId: loanId,
        amount: amount,
        turn: turn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.repayLoan(loanId: loanId, amount: amount),
    );
  }

  Future<GameCommandResult> restructureLoanAsync({
    required String playerId,
    required String loanId,
    required int turn,
  }) async {
    if (!isNetworked) {
      return restructureLoan(playerId: playerId, loanId: loanId, turn: turn);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.restructureLoan(loanId: loanId));
  }

  Future<GameCommandResult> pledgeCollateralAsync({
    required String playerId,
    required String loanId,
    required String collateralId,
    required CollateralType type,
    required int collateralValue,
    required int securedAmount,
    required int createdTurn,
  }) async {
    if (!isNetworked) {
      return pledgeCollateral(
        playerId: playerId,
        loanId: loanId,
        collateralId: collateralId,
        type: type,
        collateralValue: collateralValue,
        securedAmount: securedAmount,
        createdTurn: createdTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.pledgeCollateral(
        loanId: loanId,
        collateralId: collateralId,
        collateralType: type == CollateralType.building ? 0 : 1,
        collateralValue: collateralValue,
        securedAmount: securedAmount,
      ),
    );
  }

  Future<GameCommandResult> releaseCollateralAsync({
    required String playerId,
    required String agreementId,
    required int turn,
  }) async {
    if (!isNetworked) {
      return releaseCollateral(
        playerId: playerId,
        agreementId: agreementId,
        turn: turn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.releaseCollateral(contractId: agreementId),
    );
  }

  // ---------------------------------------------------------------------
  // Political networked command submission
  // ---------------------------------------------------------------------

  /// Establishes a Crown claim through the local engine or the authoritative
  /// host. In network mode the local state is not modified until the host
  /// broadcasts the authoritative snapshot.
  Future<GameCommandResult> establishClaimAsync({
    required String playerId,
    required ClaimType claimType,
  }) async {
    if (!isNetworked) {
      return establishClaim(playerId: playerId, claimType: claimType);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.establishClaim(claimType: claimType),
    );
  }

  /// Strengthens [playerId]'s active claim through the local engine or host.
  Future<GameCommandResult> strengthenClaimAsync({
    required String playerId,
  }) async {
    if (!isNetworked) {
      return strengthenClaim(playerId: playerId);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.strengthenClaim());
  }

  /// Challenges [claimId] on behalf of [playerId] through the local engine or
  /// the authoritative host.
  Future<GameCommandResult> challengeClaimAsync({
    required String playerId,
    required String claimId,
  }) async {
    if (!isNetworked) {
      return challengeClaim(playerId: playerId, claimId: claimId);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.challengeClaim(claimId: claimId));
  }

  /// Withdraws [playerId]'s active claim through the local engine or host.
  Future<GameCommandResult> withdrawClaimAsync({
    required String playerId,
  }) async {
    if (!isNetworked) {
      return withdrawClaim(playerId: playerId);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.withdrawClaim());
  }

  /// Grants recognition of [targetPlayerId] by [playerId] through the local
  /// engine or the authoritative host.
  Future<GameCommandResult> requestRecognitionAsync({
    required String playerId,
    required String targetPlayerId,
  }) async {
    if (!isNetworked) {
      return requestRecognition(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.requestRecognition(targetPlayerId: targetPlayerId),
    );
  }

  /// Negotiates with council [estateId] through the local engine or host.
  Future<GameCommandResult> negotiateCouncilEstateAsync({
    required String playerId,
    required EstateId estateId,
    required String concession,
  }) async {
    if (!isNetworked) {
      return negotiateCouncilEstate(
        playerId: playerId,
        estateId: estateId,
        concession: concession,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.negotiateCouncilEstate(
        estateId: estateId,
        concession: concession,
      ),
    );
  }

  /// Creates a typed political proposal through the local engine or the
  /// authoritative host. In network mode the outcome is applied only by the
  /// host broadcast.
  Future<GameCommandResult> createPoliticalProposalAsync({
    required String playerId,
    required String targetPlayerId,
    required PoliticalProposalType proposalType,
    int? influenceOffered,
    EstateId? estateId,
    String? concession,
    int? influenceGranted,
    String? commitment,
    String? supportingClaimantId,
    String? yieldingClaimantId,
    String? terms,
    String? settlement,
    int? expirationTurn,
  }) async {
    if (!isNetworked) {
      return createPoliticalProposal(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        proposalType: proposalType,
        influenceOffered: influenceOffered,
        estateId: estateId,
        concession: concession,
        influenceGranted: influenceGranted,
        commitment: commitment,
        supportingClaimantId: supportingClaimantId,
        yieldingClaimantId: yieldingClaimantId,
        terms: terms,
        settlement: settlement,
        expirationTurn: expirationTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.createPoliticalProposal(
        targetPlayerId: targetPlayerId,
        proposalType: proposalType,
        influenceOffered: influenceOffered,
        estateId: estateId,
        concession: concession,
        influenceGranted: influenceGranted,
        commitment: commitment,
        supportingClaimantId: supportingClaimantId,
        yieldingClaimantId: yieldingClaimantId,
        terms: terms,
        settlement: settlement,
        expirationTurn: expirationTurn,
      ),
    );
  }

  /// Proposes a succession agreement through the local engine or host.
  Future<GameCommandResult> proposeSuccessionAgreementAsync({
    required String playerId,
    required String targetPlayerId,
    required String supportingClaimantId,
    required String yieldingClaimantId,
    required String terms,
    int? expirationTurn,
  }) async {
    if (!isNetworked) {
      return proposeSuccessionAgreement(
        playerId: playerId,
        targetPlayerId: targetPlayerId,
        supportingClaimantId: supportingClaimantId,
        yieldingClaimantId: yieldingClaimantId,
        terms: terms,
        expirationTurn: expirationTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return createPoliticalProposalAsync(
      playerId: playerId,
      targetPlayerId: targetPlayerId,
      proposalType: PoliticalProposalType.successionAgreement,
      supportingClaimantId: supportingClaimantId,
      yieldingClaimantId: yieldingClaimantId,
      terms: terms,
      expirationTurn: expirationTurn,
    );
  }

  /// Accepts [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> acceptPoliticalProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return acceptPoliticalProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.acceptPoliticalProposal(proposalId: proposalId),
    );
  }

  /// Rejects [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> rejectPoliticalProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return rejectPoliticalProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.rejectPoliticalProposal(proposalId: proposalId),
    );
  }

  /// Withdraws [proposalId] through the local engine or the authoritative host.
  Future<GameCommandResult> withdrawPoliticalProposalAsync({
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) async {
    if (!isNetworked) {
      return withdrawPoliticalProposal(
        playerId: playerId,
        proposalId: proposalId,
        currentTurn: currentTurn,
      );
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(
      GameCommandRequest.withdrawPoliticalProposal(proposalId: proposalId),
    );
  }

  /// Endorses the claimant who owns [claimId] through the local engine or host.
  Future<GameCommandResult> endorseClaimantAsync({
    required String playerId,
    required String claimId,
  }) async {
    if (!isNetworked) {
      return endorseClaimant(playerId: playerId, claimId: claimId);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.endorseClaimant(claimId: claimId));
  }

  /// Begins the Restoration of the Crown through the local engine or host.
  Future<GameCommandResult> attemptRestorationAsync({
    required String playerId,
  }) async {
    if (!isNetworked) {
      return attemptRestoration(playerId: playerId);
    }
    if (playerId != controlledPlayerId) {
      return _fail('You can only issue commands for your own realm.');
    }
    return _submitNetwork(GameCommandRequest.attemptRestoration());
  }

  Future<GameCommandResult> _submitNetwork(GameCommandRequest request) async {
    final submit = submitCommand;
    if (submit == null) {
      return _fail('No host connection is available.');
    }
    if (!isMyTurn) {
      return _fail(
        'It is not your turn yet. Waiting for '
        '${_state.activePlayer.displayName}.',
      );
    }
    if (_submitting) {
      return _fail('A command is already being processed.');
    }
    _submitting = true;
    _networkError = null;
    notifyListeners();
    try {
      final result = await submit(request);
      _submitting = false;
      if (result.accepted) {
        return _succeed(result.message);
      }
      return _fail(result.error?.message ?? result.message);
    } catch (error) {
      _submitting = false;
      return _fail('The command could not be sent: $error');
    }
  }

  String _displayName(String playerId) =>
      _state.playerById(playerId)?.displayName ?? playerId;

  String _claimTypeName(ClaimType type) => switch (type) {
    ClaimType.dynastic => 'dynastic',
    ClaimType.politicalRecognition => 'political recognition',
    ClaimType.regionalSupport => 'regional support',
    ClaimType.councilEndorsement => 'council endorsement',
    ClaimType.majorAchievement => 'major achievement',
  };

  static int _durationOf(TreatyTerms terms) {
    if (terms is AllianceTerms) return terms.durationTurns;
    if (terms is NonAggressionTerms) return terms.durationTurns;
    if (terms is TradeTerms) return 10;
    if (terms is TributeTerms) return 10;
    if (terms is VassalageTerms) return 10;
    return 10;
  }

  static ResourceType? _resourceOf(TreatyTerms terms) {
    if (terms is TradeTerms) return terms.resource;
    if (terms is TributeTerms) return terms.resource;
    if (terms is VassalageTerms) return terms.tributeResource;
    return null;
  }

  static int? _quantityOf(TreatyTerms terms) {
    if (terms is TradeTerms) return terms.quantity;
    if (terms is TributeTerms) return terms.amount;
    if (terms is VassalageTerms) return terms.tributeAmount;
    return null;
  }

  void _handleNetworkEvent(MultiplayerEvent event) {
    if (_disposed) return;
    switch (event) {
      case GameUpdatedEvent(:final gameState):
        _state = gameState;
        _lastRoundSummary = null;
        _networkError = null;
        notifyListeners();
      case GameStartedEvent(:final gameState):
        _state = gameState;
        notifyListeners();
      case SessionEndedEvent(:final message):
        _sessionEndedMessage = message;
        notifyListeners();
      case MultiplayerErrorEvent(:final error):
        _networkError = error.message;
        notifyListeners();
      case ClientWelcomeEvent():
      case LobbyUpdatedEvent():
        return;
    }
  }

  RoundSummary _buildRoundSummary({
    required int completedRound,
    required EconomicCycleResult cycle,
  }) {
    return RoundSummary(
      completedRound: completedRound,
      nextRound: _state.round,
      nextPlayerId: _state.activePlayerId,
      nextPlayerName: _state.activePlayer.displayName,
      players: [
        for (final report in cycle.reports)
          PlayerEconomySummary(
            playerId: report.playerId,
            playerName: _state.playerById(report.playerId)!.displayName,
            factionName: _state.playerById(report.playerId)!.faction.name,
            report: report,
          ),
      ],
    );
  }

  GameCommandResult _succeed(String message, {RoundSummary? summary}) {
    final result = GameCommandResult.success(message, summary: summary);
    _lastResult = result;
    notifyListeners();
    return result;
  }

  GameCommandResult _fail(
    String message, {
    ConstructionError? constructionError,
    GameCommandError? commandError,
    DiplomacyError? diplomacyError,
    MilitaryError? militaryError,
    PoliticalError? politicalError,
    MarketError? marketError,
    TradeError? tradeError,
    ContractError? contractError,
    BankingError? bankingError,
    DebtError? debtError,
  }) {
    final result = GameCommandResult.failure(
      message,
      constructionError: constructionError,
      commandError: commandError,
      diplomacyError: diplomacyError,
      militaryError: militaryError,
      politicalError: politicalError,
      marketError: marketError,
      tradeError: tradeError,
      contractError: contractError,
      bankingError: bankingError,
      debtError: debtError,
    );
    _lastResult = result;
    notifyListeners();
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_eventSubscription?.cancel());
    final stop = shutdown;
    if (stop != null) {
      unawaited(stop());
    }
    super.dispose();
  }
}
