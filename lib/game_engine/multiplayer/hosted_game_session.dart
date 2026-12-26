import '../buildings/building_catalog.dart';
import '../commands/diplomatic_commands.dart';
import '../commands/game_commands.dart';
import '../diplomacy/proposal.dart';
import '../diplomacy/treaty.dart';
import '../economy/banking.dart';
import '../economy/contract.dart';
import '../economy/debt_collateral.dart';
import '../economy/economic_rules.dart';
import '../economy/market_rules.dart';
import '../economy/player_trade.dart';
import '../military/military_command.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../military/military_rules.dart';
import '../military/military_unit.dart';
import '../military/siege.dart';
import '../military/tactical_battle.dart';
import '../military/war.dart';
import '../politics/political_commands.dart';
import '../politics/political_proposal.dart';
import '../politics/political_rules.dart';
import '../politics/political_state.dart';
import '../world/region.dart';
import '../factions/faction.dart';
import '../game/game_difficulty.dart';
import '../game/game_initializer.dart';
import '../game/game_state.dart';
import 'lobby.dart';
import 'lobby_settings.dart';
import 'lobby_state.dart';
import 'lobby_status.dart';
import 'networking_contracts.dart';

/// Thrown when an authoritative hosted session operation is invalid outside
/// the existing lobby/command exception types.
class HostedSessionException implements Exception {
  const HostedSessionException(this.code, this.message);

  final NetworkErrorCode code;
  final String message;

  @override
  String toString() => 'HostedSessionException(${code.name}): $message';
}

/// Outcome of one accepted authoritative game command.
class HostedCommandOutcome {
  const HostedCommandOutcome({
    required this.state,
    required this.message,
    this.roundAdvanced = false,
    this.completedRound,
  });

  final GameState state;
  final String message;
  final bool roundAdvanced;
  final int? completedRound;
}

/// Pure-Dart authoritative lobby and game coordinator run by the host.
///
/// It reuses every existing domain rule: [Lobby] for lobby mutations,
/// [GameInitializer] for starting the game, and [GameCommands] for gameplay.
/// It never touches sockets or Flutter and never trusts a client-provided
/// player id, state, or resource value: callers pass the identity bound to the
/// connection and the coordinator applies the existing rules to its own
/// immutable state.
class HostedGameSession {
  HostedGameSession(this._lobbyState);

  LobbyState _lobbyState;
  GameState? _gameState;

  LobbyState get lobbyState => _lobbyState;
  GameState? get gameState => _gameState;
  bool get hasStarted => _gameState != null;
  String get hostId => _lobbyState.hostId;

  /// Adds a new player under a host-controlled id.
  ///
  /// A `readyToStart` lobby is still a pre-game lobby: normalize it to
  /// `waiting` for the domain operation, then recompute so a new unready
  /// guest correctly returns the lobby to `waiting`.
  void addPlayer(String playerId, String displayName) {
    _lobbyState = _recomputeStatus(
      Lobby.addPlayer(_asWaitingLobby(_lobbyState), playerId, displayName),
    );
  }

  /// Applies an updated settings snapshot in a pre-game lobby.
  void updateSettings(String actorId, LobbySettings settings) {
    _lobbyState = _recomputeStatus(
      Lobby.updateSettings(_asWaitingLobby(_lobbyState), actorId, settings),
    );
  }

  /// Removes [playerId] in a pre-game lobby, including when every remaining
  /// player is ready (`readyToStart`).
  void removePlayer(String actorId, String playerId) {
    _lobbyState = _recomputeStatus(
      Lobby.removePlayer(_asWaitingLobby(_lobbyState), actorId, playerId),
    );
  }

  void assignFaction(String actorId, FactionId factionId) {
    _lobbyState = Lobby.assignFaction(_lobbyState, actorId, factionId);
  }

  void setReady(String actorId, bool ready) {
    _lobbyState = Lobby.setReady(_lobbyState, actorId, ready);
  }

  static LobbyState _asWaitingLobby(LobbyState state) {
    if (state.status != LobbyStatus.readyToStart) return state;
    return state.copyWith(status: LobbyStatus.waiting);
  }

  static LobbyState _recomputeStatus(LobbyState state) {
    if (state.status != LobbyStatus.waiting &&
        state.status != LobbyStatus.readyToStart) {
      return state;
    }
    return state.copyWith(
      status: state.isReadyToStart
          ? LobbyStatus.readyToStart
          : LobbyStatus.waiting,
    );
  }

  void closeLobby(String actorId) {
    _lobbyState = Lobby.close(_lobbyState, actorId);
  }

  /// Validates and starts the game through [Lobby.start] and
  /// [GameInitializer.initialize]. State is only adopted when both succeed.
  GameState startGame(String actorId) {
    final result = Lobby.start(_lobbyState, actorId);
    final game = GameInitializer.initialize(result.configuration);
    _lobbyState = result.lobbyState;
    _gameState = game;
    return game;
  }

  /// Removes a disconnected remote player while the lobby is still waiting.
  ///
  /// Returns `true` when the lobby changed. Disconnects during a running game
  /// leave the player in the authoritative game state (no reconnect or
  /// surrender rule exists in this milestone).
  bool removeDisconnectedPlayer(String playerId) {
    if (_lobbyState.status != LobbyStatus.waiting &&
        _lobbyState.status != LobbyStatus.readyToStart) {
      return false;
    }
    if (playerId == _lobbyState.hostId) return false;
    if (_lobbyState.playerById(playerId) == null) return false;
    _lobbyState = _recomputeStatus(
      Lobby.removePlayer(
        _asWaitingLobby(_lobbyState),
        _lobbyState.hostId,
        playerId,
      ),
    );
    return true;
  }

  /// Validates and applies [request] on behalf of the connection-bound
  /// [playerId]. Domain exceptions propagate so the transport can map them to
  /// structured errors; invalid commands never change the game state.
  HostedCommandOutcome submitGameCommand(
    String playerId,
    GameCommandRequest request,
  ) {
    final state = _gameState;
    if (state == null) {
      throw const HostedSessionException(
        NetworkErrorCode.gameNotStarted,
        'The game has not started yet.',
      );
    }
    switch (request.kind) {
      case GameCommandKind.constructBuilding:
        final payload = request.payload as ConstructBuildingPayload;
        final updated = GameCommands.constructBuilding(
          state,
          playerId: playerId,
          settlementId: payload.settlementId,
          type: payload.buildingType,
        );
        _gameState = updated;
        final settlement = updated.settlementById(payload.settlementId);
        final name = BuildingCatalog.byType(payload.buildingType).name;
        return HostedCommandOutcome(
          state: updated,
          message: settlement == null
              ? '$name constructed.'
              : '$name constructed in ${settlement.name}.',
        );
      case GameCommandKind.upgradeBuilding:
        final payload = request.payload as UpgradeBuildingPayload;
        final updated = GameCommands.upgradeBuilding(
          state,
          playerId: playerId,
          settlementId: payload.settlementId,
          type: payload.buildingType,
        );
        _gameState = updated;
        final settlement = updated.settlementById(payload.settlementId);
        final name = BuildingCatalog.byType(payload.buildingType).name;
        final level = settlement?.levelOf(payload.buildingType) ?? 0;
        return HostedCommandOutcome(
          state: updated,
          message: settlement == null
              ? '$name upgraded to level $level.'
              : '$name upgraded to level $level in ${settlement.name}.',
        );
      case GameCommandKind.endTurn:
        final result = GameCommands.endTurn(state, playerId: playerId);
        _gameState = result.state;
        final message = result.roundAdvanced
            ? 'Round ${result.completedRound} is complete. '
                  'Round ${result.state.round} begins with '
                  '${result.state.activePlayer.displayName}.'
            : 'Turn ended. ${result.state.activePlayer.displayName} of '
                  '${result.state.activePlayer.faction.name} is now active.';
        return HostedCommandOutcome(
          state: result.state,
          message: message,
          roundAdvanced: result.roundAdvanced,
          completedRound: result.completedRound,
        );
      case GameCommandKind.offerProposal:
        final payload = request.payload as OfferProposalPayload;
        final terms = _buildProposalTerms(
          payload,
          playerId,
          payload.targetPlayerId,
        );
        final updated = DiplomaticCommands.propose(
          state: state,
          playerId: playerId,
          targetPlayerId: payload.targetPlayerId,
          agreementType: payload.agreementType,
          terms: terms,
          createdTurn: state.round,
          expirationTurn: state.round + payload.durationTurns,
        );
        _gameState = updated;
        return HostedCommandOutcome(
          state: updated,
          message:
              'Proposal sent to ${_displayName(updated, payload.targetPlayerId)}.',
        );
      case GameCommandKind.acceptProposal:
        final payload = request.payload as AcceptProposalPayload;
        final accepted = DiplomaticCommands.acceptProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = accepted;
        return HostedCommandOutcome(
          state: accepted,
          message: 'Proposal accepted.',
        );
      case GameCommandKind.rejectProposal:
        final payload = request.payload as RejectProposalPayload;
        final rejected = DiplomaticCommands.rejectProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = rejected;
        return HostedCommandOutcome(
          state: rejected,
          message: 'Proposal rejected.',
        );
      case GameCommandKind.withdrawProposal:
        final payload = request.payload as WithdrawProposalPayload;
        final withdrawn = DiplomaticCommands.withdrawProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = withdrawn;
        return HostedCommandOutcome(
          state: withdrawn,
          message: 'Proposal withdrawn.',
        );
      case GameCommandKind.military:
        final payload = request.payload as MilitaryCommandPayload;
        final updated = MilitaryRulesDispatch.applyCommand(
          state,
          playerId,
          payload.command.toMap(),
        );
        _gameState = updated;
        return HostedCommandOutcome(
          state: updated,
          message: 'Military command executed.',
        );
      case GameCommandKind.terminateTreaty:
        final payload = request.payload as TerminateTreatyPayload;
        final terminated = DiplomaticCommands.terminateTreaty(
          state: state,
          playerId: playerId,
          treatyId: payload.treatyId,
          currentTurn: state.round,
        );
        _gameState = terminated;
        return HostedCommandOutcome(
          state: terminated,
          message: 'Treaty terminated.',
        );
      case GameCommandKind.marketBuy:
        final payload = request.payload as MarketBuyPayload;
        final bought = MarketRules.buyFromMarket(
          state: state,
          playerId: playerId,
          marketId: payload.marketId,
          resource: payload.resource,
          quantity: payload.quantity,
          turn: state.round,
        );
        _gameState = bought;
        return HostedCommandOutcome(
          state: bought,
          message:
              'Bought ${payload.quantity} ${payload.resource.displayName} from the market.',
        );
      case GameCommandKind.marketSell:
        final payload = request.payload as MarketSellPayload;
        final sold = MarketRules.sellToMarket(
          state: state,
          playerId: playerId,
          marketId: payload.marketId,
          resource: payload.resource,
          quantity: payload.quantity,
          turn: state.round,
        );
        _gameState = sold;
        return HostedCommandOutcome(
          state: sold,
          message:
              'Sold ${payload.quantity} ${payload.resource.displayName} to the market.',
        );
      case GameCommandKind.createTradeOffer:
        final payload = request.payload as CreateTradeOfferPayload;
        final offered = ResourceInventory.fromMap(
          {for (final t in ResourceType.values) t: 0}
            ..[payload.offeredResource] = payload.offeredQuantity,
        );
        final requested =
            payload.requestedResource == null ||
                payload.requestedQuantity == null
            ? ResourceInventory.fromMap(
                {for (final t in ResourceType.values) t: 0}
                  ..[ResourceType.crown] =
                      payload.pricePerUnit ?? 0 * payload.offeredQuantity,
              )
            : ResourceInventory.fromMap(
                {for (final t in ResourceType.values) t: 0}
                  ..[payload.requestedResource!] = payload.requestedQuantity!,
              );
        final offeredOffer = TradeRules.createOffer(
          state: state,
          offererId: playerId,
          receiverId: payload.targetPlayerId,
          offered: offered,
          requested: requested,
          pricePerUnit: payload.pricePerUnit ?? 0,
          createdTurn: state.round,
          expirationTurn: payload.expirationTurn,
        );
        _gameState = offeredOffer;
        return HostedCommandOutcome(
          state: offeredOffer,
          message:
              'Trade offer sent to '
              '${_displayName(offeredOffer, payload.targetPlayerId)}.',
        );
      case GameCommandKind.acceptTradeOffer:
        final payload = request.payload as AcceptTradeOfferPayload;
        final accepted = TradeRules.acceptOffer(
          state: state,
          playerId: playerId,
          offerId: payload.offerId,
          currentTurn: state.round,
        );
        _gameState = accepted;
        return HostedCommandOutcome(
          state: accepted,
          message: 'Trade offer accepted.',
        );
      case GameCommandKind.rejectTradeOffer:
        final payload = request.payload as RejectTradeOfferPayload;
        final rejected = TradeRules.rejectOffer(
          state: state,
          playerId: playerId,
          offerId: payload.offerId,
          currentTurn: state.round,
        );
        _gameState = rejected;
        return HostedCommandOutcome(
          state: rejected,
          message: 'Trade offer rejected.',
        );
      case GameCommandKind.cancelTradeOffer:
        final payload = request.payload as CancelTradeOfferPayload;
        final cancelled = TradeRules.cancelOffer(
          state: state,
          playerId: playerId,
          offerId: payload.offerId,
          currentTurn: state.round,
        );
        _gameState = cancelled;
        return HostedCommandOutcome(
          state: cancelled,
          message: 'Trade offer cancelled.',
        );
      case GameCommandKind.createContract:
        final payload = request.payload as CreateContractPayload;
        final terms = ContractTerms(
          resource: payload.resource,
          quantity: payload.quantity,
          pricePerUnit: payload.pricePerUnit,
          frequencyTurns: payload.frequencyTurns,
          durationTurns: payload.durationTurns,
          obligedParty: payload.obligor
              ? ObligationParty.partyA
              : ObligationParty.partyB,
          penaltyCrowns: payload.penaltyCrowns,
        );
        final contracted = ContractRules.createContract(
          state: state,
          partyA: playerId,
          partyB: payload.targetPlayerId,
          type: ContractType.fixedPriceTrade,
          terms: terms,
          createdTurn: state.round,
          startTurn: state.round,
          durationTurns: payload.durationTurns,
        );
        _gameState = contracted;
        return HostedCommandOutcome(
          state: contracted,
          message:
              'Commercial contract created with '
              '${_displayName(contracted, payload.targetPlayerId)}.',
        );
      case GameCommandKind.terminateContract:
        final payload = request.payload as TerminateContractPayload;
        final terminated = ContractRules.terminate(
          state: state,
          playerId: playerId,
          contractId: payload.contractId,
          currentTurn: state.round,
        );
        _gameState = terminated;
        return HostedCommandOutcome(
          state: terminated,
          message: 'Contract terminated.',
        );
      case GameCommandKind.deposit:
        final payload = request.payload as DepositPayload;
        final deposited = BankingRules.deposit(
          state: state,
          playerId: playerId,
          amount: payload.amount,
          turn: state.round,
        );
        _gameState = deposited;
        return HostedCommandOutcome(
          state: deposited,
          message: 'Deposited ${payload.amount} CR to the bank.',
        );
      case GameCommandKind.withdraw:
        final payload = request.payload as WithdrawPayload;
        final withdrawn = BankingRules.withdraw(
          state: state,
          playerId: playerId,
          amount: payload.amount,
        );
        _gameState = withdrawn;
        return HostedCommandOutcome(
          state: withdrawn,
          message: 'Withdrew ${payload.amount} CR from the bank.',
        );
      case GameCommandKind.createLoan:
        final payload = request.payload as CreateLoanPayload;
        final loaned = BankingRules.createLoan(
          state: state,
          lenderId: payload.targetPlayerId,
          borrowerId: playerId,
          principal: payload.amount,
          interestRateBasisPoints: payload.interestRateBasisPoints,
          creationTurn: state.round,
          dueTurn: payload.dueTurn,
        );
        _gameState = loaned;
        return HostedCommandOutcome(
          state: loaned,
          message:
              'Loan of ${payload.amount} CR received from '
              '${_displayName(loaned, payload.targetPlayerId)}.',
        );
      case GameCommandKind.repayLoan:
        final payload = request.payload as RepayLoanPayload;
        final repaid = BankingRules.repay(
          state: state,
          borrowerId: playerId,
          loanId: payload.loanId,
          amount: payload.amount,
          turn: state.round,
        );
        _gameState = repaid;
        return HostedCommandOutcome(
          state: repaid,
          message: 'Repaid ${payload.amount} CR on loan ${payload.loanId}.',
        );
      case GameCommandKind.restructureLoan:
        final payload = request.payload as RestructureLoanPayload;
        final loan = state.bankingState.loans.firstWhere(
          (l) => l.id == payload.loanId,
          orElse: () => throw const HostedSessionException(
            NetworkErrorCode.invalidCommand,
            'Unknown loan.',
          ),
        );
        final restructured = BankingRules.restructure(
          state: state,
          playerId: playerId,
          loanId: payload.loanId,
          terms: LoanTerms(
            newBalance: loan.remainingBalance,
            newInterestRateBasisPoints: loan.interestRateBasisPoints,
            newSchedule: Map<int, int>.of(loan.schedule),
          ),
          turn: state.round,
        );
        _gameState = restructured;
        return HostedCommandOutcome(
          state: restructured,
          message: 'Loan ${payload.loanId} restructured.',
        );
      case GameCommandKind.pledgeCollateral:
        final payload = request.payload as PledgeCollateralPayload;
        final type = payload.collateralType == 0
            ? CollateralType.building
            : CollateralType.treasury;
        final pledged = DebtRules.pledgeCollateral(
          state: state,
          playerId: playerId,
          loanId: payload.loanId,
          type: type,
          collateralId: payload.collateralId,
          collateralValue: payload.collateralValue,
          securedAmount: payload.securedAmount,
          createdTurn: state.round,
        );
        _gameState = pledged;
        return HostedCommandOutcome(
          state: pledged,
          message: 'Collateral pledged to secure loan ${payload.loanId}.',
        );
      case GameCommandKind.releaseCollateral:
        final payload = request.payload as ReleaseCollateralPayload;
        final released = DebtRules.releaseCollateral(
          state: state,
          playerId: playerId,
          agreementId: payload.contractId,
          turn: state.round,
        );
        _gameState = released;
        return HostedCommandOutcome(
          state: released,
          message: 'Collateral released.',
        );
      case GameCommandKind.establishClaim:
        final payload = request.payload as EstablishClaimPayload;
        final established = PoliticalCommands.establishClaim(
          state: state,
          playerId: playerId,
          claimType: payload.claimType,
          turn: state.round,
        );
        _gameState = established;
        return HostedCommandOutcome(
          state: established,
          message: 'Claim to the Crown established.',
        );
      case GameCommandKind.strengthenClaim:
        final strengthened = PoliticalCommands.strengthenClaim(
          state: state,
          playerId: playerId,
          turn: state.round,
        );
        _gameState = strengthened;
        return HostedCommandOutcome(
          state: strengthened,
          message: 'Claim to the Crown strengthened.',
        );
      case GameCommandKind.challengeClaim:
        final payload = request.payload as ChallengeClaimPayload;
        final challenged = PoliticalCommands.challengeClaim(
          state: state,
          challengerId: playerId,
          claimId: payload.claimId,
          turn: state.round,
        );
        _gameState = challenged;
        return HostedCommandOutcome(
          state: challenged,
          message: 'Claim challenged.',
        );
      case GameCommandKind.withdrawClaim:
        final withdrawn = PoliticalCommands.withdrawClaim(
          state: state,
          playerId: playerId,
          turn: state.round,
        );
        _gameState = withdrawn;
        return HostedCommandOutcome(
          state: withdrawn,
          message: 'Claim to the Crown withdrawn.',
        );
      case GameCommandKind.requestRecognition:
        final payload = request.payload as RequestRecognitionPayload;
        final recognized = PoliticalCommands.grantRecognition(
          state: state,
          playerId: playerId,
          targetPlayerId: payload.targetPlayerId,
          turn: state.round,
        );
        _gameState = recognized;
        return HostedCommandOutcome(
          state: recognized,
          message:
              'Recognition granted to '
              '${_displayName(recognized, payload.targetPlayerId)}.',
        );
      case GameCommandKind.negotiateCouncilEstate:
        final payload = request.payload as NegotiateCouncilEstatePayload;
        final negotiated = PoliticalCommands.negotiateWithEstate(
          state: state,
          playerId: playerId,
          estateId: payload.estateId,
          concession: payload.concession,
          turn: state.round,
        );
        _gameState = negotiated;
        return HostedCommandOutcome(
          state: negotiated,
          message: 'Negotiated with ${estateDisplayName(payload.estateId)}.',
        );
      case GameCommandKind.createPoliticalProposal:
        final payload = request.payload as CreatePoliticalProposalPayload;
        _validateProposalExpiration(payload.expirationTurn, state.round);
        final terms = _buildPoliticalProposalTerms(payload, playerId);
        final proposed = PoliticalCommands.createProposal(
          state: state,
          playerId: playerId,
          targetPlayerId: payload.targetPlayerId,
          type: payload.proposalType,
          terms: terms,
          createdTurn: state.round,
          expirationTurn: payload.expirationTurn,
        );
        _gameState = proposed;
        return HostedCommandOutcome(
          state: proposed,
          message:
              'Political proposal sent to '
              '${_displayName(proposed, payload.targetPlayerId)}.',
        );
      case GameCommandKind.acceptPoliticalProposal:
        final payload = request.payload as AcceptPoliticalProposalPayload;
        _rejectExpiredProposal(state, payload.proposalId);
        final accepted = PoliticalCommands.acceptProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = accepted;
        return HostedCommandOutcome(
          state: accepted,
          message: 'Political proposal accepted.',
        );
      case GameCommandKind.rejectPoliticalProposal:
        final payload = request.payload as RejectPoliticalProposalPayload;
        _rejectExpiredProposal(state, payload.proposalId);
        final rejected = PoliticalCommands.rejectProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = rejected;
        return HostedCommandOutcome(
          state: rejected,
          message: 'Political proposal rejected.',
        );
      case GameCommandKind.withdrawPoliticalProposal:
        final payload = request.payload as WithdrawPoliticalProposalPayload;
        _rejectExpiredProposal(state, payload.proposalId);
        final withdrawn = PoliticalCommands.withdrawProposal(
          state: state,
          playerId: playerId,
          proposalId: payload.proposalId,
          currentTurn: state.round,
        );
        _gameState = withdrawn;
        return HostedCommandOutcome(
          state: withdrawn,
          message: 'Political proposal withdrawn.',
        );
      case GameCommandKind.endorseClaimant:
        final payload = request.payload as EndorseClaimantPayload;
        final endorsed = PoliticalCommands.supportClaimant(
          state: state,
          supporterId: playerId,
          claimId: payload.claimId,
          turn: state.round,
        );
        _gameState = endorsed;
        return HostedCommandOutcome(
          state: endorsed,
          message: 'Claimant endorsed.',
        );
      case GameCommandKind.proposeSuccessionAgreement:
        final payload = request.payload as ProposeSuccessionAgreementPayload;
        _validateProposalExpiration(payload.expirationTurn, state.round);
        final proposed = PoliticalCommands.createProposal(
          state: state,
          playerId: playerId,
          targetPlayerId: payload.targetPlayerId,
          type: PoliticalProposalType.successionAgreement,
          terms: SuccessionAgreementTerms(
            otherClaimantId: payload.targetPlayerId,
            supportingClaimantId: payload.supportingClaimantId,
            yieldingClaimantId: payload.yieldingClaimantId,
            terms: payload.terms,
          ),
          createdTurn: state.round,
          expirationTurn: payload.expirationTurn,
        );
        _gameState = proposed;
        return HostedCommandOutcome(
          state: proposed,
          message:
              'Succession agreement proposed to '
              '${_displayName(proposed, payload.targetPlayerId)}.',
        );
      case GameCommandKind.attemptRestoration:
        final restored = PoliticalCommands.beginRestoration(
          state: state,
          playerId: playerId,
          turn: state.round,
        );
        _gameState = restored;
        return HostedCommandOutcome(
          state: restored,
          message: 'Restoration of the Crown begun.',
        );
    }
  }

  /// Creates a new lobby with optional host faction and settings overrides.
  static LobbyState createLobby({
    required String lobbyId,
    required String hostId,
    required String hostDisplayName,
    FactionId? hostFactionId,
    required int maxPlayers,
    required GameDifficulty difficulty,
    required int seed,
  }) => Lobby.create(
    LobbyCreationConfig(
      lobbyId: lobbyId,
      hostId: hostId,
      hostDisplayName: hostDisplayName,
      hostFactionId: hostFactionId,
      maxPlayers: maxPlayers,
      difficulty: difficulty,
      seed: seed,
    ),
  );

  /// Builds the [TreatyTerms] for a proposal from a command payload.
  static TreatyTerms _buildProposalTerms(
    OfferProposalPayload payload,
    String proposerId,
    String receiverId,
  ) {
    final type = payload.agreementType;
    final resource = payload.resource;
    final quantity = payload.quantity ?? 0;
    switch (type) {
      case AgreementType.alliance:
        return AllianceTerms(payload.durationTurns);
      case AgreementType.nonAggressionPact:
        return NonAggressionTerms(payload.durationTurns);
      case AgreementType.tradeAgreement:
        return TradeTerms(
          payerId: proposerId,
          recipientId: receiverId,
          resource: resource!,
          quantity: quantity,
        );
      case AgreementType.tribute:
        return TributeTerms(
          payerId: proposerId,
          recipientId: receiverId,
          resource: resource!,
          amount: quantity,
        );
      case AgreementType.vassalage:
        return VassalageTerms(
          vassalId: proposerId,
          overlordId: receiverId,
          tributeResource: resource!,
          tributeAmount: quantity,
        );
    }
  }

  static PoliticalProposalTerms _buildPoliticalProposalTerms(
    CreatePoliticalProposalPayload payload,
    String proposerId,
  ) {
    return PoliticalCommands.buildProposalTerms(
      type: payload.proposalType,
      proposerId: proposerId,
      receiverId: payload.targetPlayerId,
      influenceOffered: payload.influenceOffered,
      estateId: payload.estateId,
      concession: payload.concession,
      influenceGranted: payload.influenceGranted,
      commitment: payload.commitment,
      supportingClaimantId: payload.supportingClaimantId,
      yieldingClaimantId: payload.yieldingClaimantId,
      terms: payload.terms,
      settlement: payload.settlement,
    );
  }

  static void _validateProposalExpiration(int? expirationTurn, int round) {
    if (expirationTurn != null && expirationTurn <= round) {
      throw const PoliticalException(
        PoliticalError.invalidTerms,
        'A proposal expiration turn must be after the current turn.',
      );
    }
  }

  static void _rejectExpiredProposal(GameState state, String proposalId) {
    for (final proposal in state.politicalState.proposals) {
      if (proposal.id == proposalId &&
          proposal.isPending &&
          proposal.isExpiredAt(state.round)) {
        throw PoliticalException(
          PoliticalError.proposalExpired,
          'This proposal expired on turn ${proposal.expirationTurn}.',
        );
      }
    }
  }

  static String _displayName(GameState state, String playerId) {
    final player = state.playerById(playerId);
    return player?.displayName ?? playerId;
  }
}
