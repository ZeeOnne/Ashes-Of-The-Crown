import '../buildings/building.dart';
import '../diplomacy/proposal.dart';
import '../diplomacy/treaty.dart';
import '../factions/faction.dart';
import '../game/game_state.dart';
import '../military/military_command.dart';
import '../politics/council_of_aetherion.dart';
import '../politics/crown_claim.dart';
import '../politics/political_proposal.dart';
import '../resources/resource_type.dart';
import 'lobby.dart';
import 'lobby_state.dart';
import 'lobby_settings.dart';

/// Version of the LAN multiplayer protocol spoken by host and clients.
const int multiplayerProtocolVersion = 1;

/// Default TCP port used by a player-hosted LAN lobby.
const int defaultLanPort = 40404;

/// Machine-readable reasons a multiplayer request can be rejected.
enum NetworkErrorCode {
  invalidMessage,
  unsupportedVersion,
  notAuthenticated,
  invalidIdentity,
  unauthorized,
  lobbyFull,
  duplicateFaction,
  playerNotFound,
  lobbyStartedOrClosed,
  invalidSettings,
  invalidPlayerProfile,
  lobbyNotReady,
  invalidCommand,
  outOfTurn,
  invalidAction,
  gameNotStarted,
  connectionFailed,
  connectionLost,
  timeout,
  hostClosed,
  internalError,
  protocolError,
  invalidInvitationCode,
  invitationExpired,
  invitationClosed,
  rateLimited,
  joinRejected,
  joinTimedOut,
  relayUnavailable,
  handshakeFailed,
  replayDetected,
  payloadTooLarge,
}

/// A structured protocol error shared by host, client and UI layers.
class NetworkError {
  const NetworkError(this.code, this.message);

  final NetworkErrorCode code;
  final String message;

  @override
  String toString() => 'NetworkError(${code.name}): $message';
}

/// Outcome of a host or client operation. Expected validation failures are
/// returned as rejected results instead of thrown exceptions.
class MultiplayerOperationResult {
  const MultiplayerOperationResult.accepted([String message = ''])
    : accepted = true,
      _message = message,
      error = null;

  const MultiplayerOperationResult.rejected(NetworkError this.error)
    : accepted = false,
      _message = '';

  MultiplayerOperationResult.rejectedMessage(
    NetworkErrorCode code,
    String message,
  ) : accepted = false,
      _message = message,
      error = NetworkError(code, message);

  final bool accepted;
  final String _message;
  final NetworkError? error;

  /// Human-readable outcome; rejected results fall back to the error message
  /// so callers always have something useful to display.
  String get message => _message.isNotEmpty ? _message : (error?.message ?? '');
}

/// Outcome of the host starting a lobby game.
class MultiplayerGameStartResult {
  const MultiplayerGameStartResult.accepted(GameState this.gameState)
    : error = null;

  const MultiplayerGameStartResult.rejected(NetworkError this.error)
    : gameState = null;

  final GameState? gameState;
  final NetworkError? error;

  bool get accepted => gameState != null;
}

/// A gameplay action a player asks the authoritative host to apply.
///
/// The command carries a single typed, validated [GameCommandPayload].
/// [kind] is derived from the payload, so a request can never pair a command
/// kind with unrelated or missing fields. New command families (diplomacy,
/// military, economy) add payload subtypes rather than nullable fields here,
/// which keeps this constructor from ever-growing.
class GameCommandRequest {
  const GameCommandRequest(this.payload);

  /// The typed, validated command payload.
  final GameCommandPayload payload;

  /// The command kind, derived from [payload].
  GameCommandKind get kind => payload.kind;

  /// Serializes this request to the JSON-friendly map sent over the wire,
  /// including the command [kind].
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    ...payload.toJson(),
  };

  /// Parses [json] into a [GameCommandRequest], validating every field against
  /// the payload type matching the command [kind]. Throws [ArgumentError]
  /// when the kind is unknown or any field is missing or invalid.
  factory GameCommandRequest.fromJson(Map<String, Object?> json) {
    final kindName = json['kind'];
    if (kindName is! String) {
      throw ArgumentError('gameCommand requires a string "kind".');
    }
    final kind = GameCommandKind.values.firstWhere(
      (candidate) => candidate.name == kindName,
      orElse: () => throw ArgumentError('Unknown game command "$kindName".'),
    );
    final fields = Map<String, Object?>.from(json)..remove('kind');
    return GameCommandRequest(GameCommandPayload.fromJson(kind, fields));
  }

  // ------------------------------------------------------------------
  // Existing game commands

  GameCommandRequest.constructBuilding({
    required String settlementId,
    required BuildingType buildingType,
  }) : payload = ConstructBuildingPayload(
         settlementId: settlementId,
         buildingType: buildingType,
       );

  GameCommandRequest.upgradeBuilding({
    required String settlementId,
    required BuildingType buildingType,
  }) : payload = UpgradeBuildingPayload(
         settlementId: settlementId,
         buildingType: buildingType,
       );

  const GameCommandRequest.endTurn() : payload = const EndTurnPayload();

  // ------------------------------------------------------------------
  // Diplomacy commands

  /// Proposes a diplomatic agreement to [targetPlayerId].
  GameCommandRequest.offerProposal({
    required String targetPlayerId,
    required AgreementType agreementType,
    required int durationTurns,
    ResourceType? resource,
    int? quantity,
  }) : payload = OfferProposalPayload(
         targetPlayerId: targetPlayerId,
         agreementType: agreementType,
         durationTurns: durationTurns,
         resource: resource,
         quantity: quantity,
       );

  /// Accepts [proposalId].
  GameCommandRequest.acceptProposal({required String proposalId})
    : payload = AcceptProposalPayload(proposalId: proposalId);

  /// Rejects [proposalId].
  GameCommandRequest.rejectProposal({required String proposalId})
    : payload = RejectProposalPayload(proposalId: proposalId);

  /// Withdraws [proposalId].
  GameCommandRequest.withdrawProposal({required String proposalId})
    : payload = WithdrawProposalPayload(proposalId: proposalId);

  /// Terminates [treatyId].
  GameCommandRequest.terminateTreaty({required String treatyId})
    : payload = TerminateTreatyPayload(treatyId: treatyId);

  // ------------------------------------------------------------------
  // Military commands

  GameCommandRequest.military({
    required GameCommandKind kind,
    required Map<String, Object?> data,
  }) : payload = MilitaryCommandPayload.fromMap(data) {
    if (kind != GameCommandKind.military) {
      throw ArgumentError(
        'Military commands require GameCommandKind.military.',
      );
    }
  }

  // ------------------------------------------------------------------
  // Advanced economy commands (Milestone 13)

  /// Buys [quantity] of [resource] from [marketId].
  GameCommandRequest.marketBuy({
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) : payload = MarketBuyPayload(
         marketId: marketId,
         resource: resource,
         quantity: quantity,
       );

  /// Sells [quantity] of [resource] to [marketId].
  GameCommandRequest.marketSell({
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) : payload = MarketSellPayload(
         marketId: marketId,
         resource: resource,
         quantity: quantity,
       );

  /// Creates a trade offer from the acting player to [targetPlayerId].
  GameCommandRequest.createTradeOffer({
    required String targetPlayerId,
    required ResourceType offeredResource,
    required int offeredQuantity,
    ResourceType? requestedResource,
    int? requestedQuantity,
    int? pricePerUnit,
    required int expirationTurn,
  }) : payload = CreateTradeOfferPayload(
         targetPlayerId: targetPlayerId,
         offeredResource: offeredResource,
         offeredQuantity: offeredQuantity,
         requestedResource: requestedResource,
         requestedQuantity: requestedQuantity,
         pricePerUnit: pricePerUnit,
         expirationTurn: expirationTurn,
       );

  /// Accepts [offerId].
  GameCommandRequest.acceptTradeOffer({required String offerId})
    : payload = AcceptTradeOfferPayload(offerId: offerId);

  /// Rejects [offerId].
  GameCommandRequest.rejectTradeOffer({required String offerId})
    : payload = RejectTradeOfferPayload(offerId: offerId);

  /// Cancels [offerId].
  GameCommandRequest.cancelTradeOffer({required String offerId})
    : payload = CancelTradeOfferPayload(offerId: offerId);

  /// Creates a commercial contract with [targetPlayerId].
  GameCommandRequest.createContract({
    required String targetPlayerId,
    required ResourceType resource,
    required int quantity,
    required int pricePerUnit,
    required int frequencyTurns,
    required int durationTurns,
    required int penaltyCrowns,
    required bool obligor,
  }) : payload = CreateContractPayload(
         targetPlayerId: targetPlayerId,
         resource: resource,
         quantity: quantity,
         pricePerUnit: pricePerUnit,
         frequencyTurns: frequencyTurns,
         durationTurns: durationTurns,
         penaltyCrowns: penaltyCrowns,
         obligor: obligor,
       );

  /// Terminates [contractId].
  GameCommandRequest.terminateContract({required String contractId})
    : payload = TerminateContractPayload(contractId: contractId);

  /// Deposits [amount] Crowns into the acting player's bank account.
  GameCommandRequest.deposit({required int amount})
    : payload = DepositPayload(amount: amount);

  /// Withdraws [amount] Crowns from the acting player's bank account.
  GameCommandRequest.withdraw({required int amount})
    : payload = WithdrawPayload(amount: amount);

  /// Creates a loan of [principal] Crowns from [targetPlayerId] (lender) to
  /// the acting player (borrower), due at [dueTurn].
  GameCommandRequest.createLoan({
    required String targetPlayerId,
    required int amount,
    required int interestRateBasisPoints,
    required int dueTurn,
  }) : payload = CreateLoanPayload(
         targetPlayerId: targetPlayerId,
         amount: amount,
         interestRateBasisPoints: interestRateBasisPoints,
         dueTurn: dueTurn,
       );

  /// Repays [amount] toward [loanId].
  GameCommandRequest.repayLoan({required String loanId, required int amount})
    : payload = RepayLoanPayload(loanId: loanId, amount: amount);

  /// Restructures [loanId].
  GameCommandRequest.restructureLoan({required String loanId})
    : payload = RestructureLoanPayload(loanId: loanId);

  /// Pledges [collateralId] ([collateralType]) worth [collateralValue] to
  /// secure [loanId] for [securedAmount].
  GameCommandRequest.pledgeCollateral({
    required String loanId,
    required String collateralId,
    required int collateralType,
    required int collateralValue,
    required int securedAmount,
  }) : payload = PledgeCollateralPayload(
         loanId: loanId,
         collateralId: collateralId,
         collateralType: collateralType,
         collateralValue: collateralValue,
         securedAmount: securedAmount,
       );

  /// Releases [contractId]... no, releases collateral [contractId] placeholder.
  GameCommandRequest.releaseCollateral({required String contractId})
    : payload = ReleaseCollateralPayload(contractId: contractId);

  // ------------------------------------------------------------------
  // Political commands (Milestone 14)

  /// Establishes a claim to the Crown on [claimType] grounds.
  GameCommandRequest.establishClaim({required ClaimType claimType})
    : payload = EstablishClaimPayload(claimType: claimType);

  /// Strengthens the acting player's active claim.
  GameCommandRequest.strengthenClaim() : payload = StrengthenClaimPayload();

  /// Challenges [claimId].
  GameCommandRequest.challengeClaim({required String claimId})
    : payload = ChallengeClaimPayload(claimId: claimId);

  /// Withdraws the acting player's active claim.
  GameCommandRequest.withdrawClaim() : payload = WithdrawClaimPayload();

  /// Requests/gives recognition to [targetPlayerId].
  GameCommandRequest.requestRecognition({required String targetPlayerId})
    : payload = RequestRecognitionPayload(targetPlayerId: targetPlayerId);

  /// Negotiates with council [estateId], offering [concession].
  GameCommandRequest.negotiateCouncilEstate({
    required EstateId estateId,
    required String concession,
  }) : payload = NegotiateCouncilEstatePayload(
         estateId: estateId,
         concession: concession,
       );

  /// Creates a typed political proposal for [targetPlayerId].
  GameCommandRequest.createPoliticalProposal({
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
  }) : payload = CreatePoliticalProposalPayload(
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

  /// Accepts political [proposalId].
  GameCommandRequest.acceptPoliticalProposal({required String proposalId})
    : payload = AcceptPoliticalProposalPayload(proposalId: proposalId);

  /// Rejects political [proposalId].
  GameCommandRequest.rejectPoliticalProposal({required String proposalId})
    : payload = RejectPoliticalProposalPayload(proposalId: proposalId);

  /// Withdraws political [proposalId].
  GameCommandRequest.withdrawPoliticalProposal({required String proposalId})
    : payload = WithdrawPoliticalProposalPayload(proposalId: proposalId);

  /// Endorses the claimant who owns [claimId].
  GameCommandRequest.endorseClaimant({required String claimId})
    : payload = EndorseClaimantPayload(claimId: claimId);

  /// Proposes a succession agreement to [targetPlayerId].
  GameCommandRequest.proposeSuccessionAgreement({
    required String targetPlayerId,
    required String supportingClaimantId,
    required String yieldingClaimantId,
    required String terms,
    int? expirationTurn,
  }) : payload = ProposeSuccessionAgreementPayload(
         targetPlayerId: targetPlayerId,
         supportingClaimantId: supportingClaimantId,
         yieldingClaimantId: yieldingClaimantId,
         terms: terms,
         expirationTurn: expirationTurn,
       );

  /// Attempts to begin the Restoration of the Crown.
  GameCommandRequest.attemptRestoration()
    : payload = AttemptRestorationPayload();

  @override
  String toString() => 'GameCommandRequest(${kind.name})';
}

/// A typed, validated payload for a single gameplay command.
///
/// Payloads are grouped by feature: existing game commands, diplomacy
/// commands, military commands and economic commands. Each payload carries
/// only the fields its command needs and validates them in its constructor,
/// so a [GameCommandRequest] can never hold an inconsistent combination of a
/// command kind and unrelated fields.
sealed class GameCommandPayload {
  const GameCommandPayload();

  /// The command kind this payload represents.
  GameCommandKind get kind;

  /// Serializes this payload to the JSON-friendly fields sent over the wire,
  /// excluding the command [kind] (which is sent separately).
  Map<String, Object?> toJson();

  /// Parses [json] into the payload matching [kind]. Throws [ArgumentError]
  /// when any field is missing or invalid.
  factory GameCommandPayload.fromJson(
    GameCommandKind kind,
    Map<String, Object?> json,
  ) {
    switch (kind) {
      case GameCommandKind.endTurn:
        return EndTurnPayload.fromJson(json);
      case GameCommandKind.constructBuilding:
        return ConstructBuildingPayload.fromJson(json);
      case GameCommandKind.upgradeBuilding:
        return UpgradeBuildingPayload.fromJson(json);
      case GameCommandKind.offerProposal:
        return OfferProposalPayload.fromJson(json);
      case GameCommandKind.acceptProposal:
        return AcceptProposalPayload.fromJson(json);
      case GameCommandKind.rejectProposal:
        return RejectProposalPayload.fromJson(json);
      case GameCommandKind.withdrawProposal:
        return WithdrawProposalPayload.fromJson(json);
      case GameCommandKind.terminateTreaty:
        return TerminateTreatyPayload.fromJson(json);
      case GameCommandKind.military:
        return MilitaryCommandPayload.fromJson(json);
      case GameCommandKind.marketBuy:
        return MarketBuyPayload.fromJson(json);
      case GameCommandKind.marketSell:
        return MarketSellPayload.fromJson(json);
      case GameCommandKind.createTradeOffer:
        return CreateTradeOfferPayload.fromJson(json);
      case GameCommandKind.acceptTradeOffer:
        return AcceptTradeOfferPayload.fromJson(json);
      case GameCommandKind.rejectTradeOffer:
        return RejectTradeOfferPayload.fromJson(json);
      case GameCommandKind.cancelTradeOffer:
        return CancelTradeOfferPayload.fromJson(json);
      case GameCommandKind.createContract:
        return CreateContractPayload.fromJson(json);
      case GameCommandKind.terminateContract:
        return TerminateContractPayload.fromJson(json);
      case GameCommandKind.deposit:
        return DepositPayload.fromJson(json);
      case GameCommandKind.withdraw:
        return WithdrawPayload.fromJson(json);
      case GameCommandKind.createLoan:
        return CreateLoanPayload.fromJson(json);
      case GameCommandKind.repayLoan:
        return RepayLoanPayload.fromJson(json);
      case GameCommandKind.restructureLoan:
        return RestructureLoanPayload.fromJson(json);
      case GameCommandKind.pledgeCollateral:
        return PledgeCollateralPayload.fromJson(json);
      case GameCommandKind.releaseCollateral:
        return ReleaseCollateralPayload.fromJson(json);
      case GameCommandKind.establishClaim:
        return EstablishClaimPayload.fromJson(json);
      case GameCommandKind.strengthenClaim:
        return StrengthenClaimPayload.fromJson(json);
      case GameCommandKind.challengeClaim:
        return ChallengeClaimPayload.fromJson(json);
      case GameCommandKind.withdrawClaim:
        return WithdrawClaimPayload.fromJson(json);
      case GameCommandKind.requestRecognition:
        return RequestRecognitionPayload.fromJson(json);
      case GameCommandKind.negotiateCouncilEstate:
        return NegotiateCouncilEstatePayload.fromJson(json);
      case GameCommandKind.createPoliticalProposal:
        return CreatePoliticalProposalPayload.fromJson(json);
      case GameCommandKind.acceptPoliticalProposal:
        return AcceptPoliticalProposalPayload.fromJson(json);
      case GameCommandKind.rejectPoliticalProposal:
        return RejectPoliticalProposalPayload.fromJson(json);
      case GameCommandKind.withdrawPoliticalProposal:
        return WithdrawPoliticalProposalPayload.fromJson(json);
      case GameCommandKind.endorseClaimant:
        return EndorseClaimantPayload.fromJson(json);
      case GameCommandKind.proposeSuccessionAgreement:
        return ProposeSuccessionAgreementPayload.fromJson(json);
      case GameCommandKind.attemptRestoration:
        return AttemptRestorationPayload.fromJson(json);
    }
  }
}

// ------------------------------------------------------------------
// Field parsing helpers shared by every payload family.

String _requiredString(Object? raw, String field) {
  if (raw is! String || raw.trim().isEmpty) {
    throw ArgumentError('$field must be a non-empty string.');
  }
  return raw.trim();
}

int _requiredInt(Object? raw, String field) {
  if (raw is! int) {
    throw ArgumentError('$field must be an integer.');
  }
  return raw;
}

int _positiveInt(Object? raw, String field) {
  final value = _requiredInt(raw, field);
  if (value < 1) {
    throw ArgumentError('$field must be a positive integer.');
  }
  return value;
}

int _nonNegativeInt(Object? raw, String field) {
  final value = _requiredInt(raw, field);
  if (value < 0) {
    throw ArgumentError('$field must not be negative.');
  }
  return value;
}

bool _requiredBool(Object? raw, String field) {
  if (raw is! bool) {
    throw ArgumentError('$field must be a boolean.');
  }
  return raw;
}

T _enumByName<T extends Enum>(Iterable<T> values, Object? raw, String field) {
  if (raw is! String) {
    throw ArgumentError('$field must be a string.');
  }
  return values.firstWhere(
    (candidate) => candidate.name == raw,
    orElse: () => throw ArgumentError('Unknown $field "$raw".'),
  );
}

T? _optionalEnum<T extends Enum>(
  Iterable<T> values,
  Object? raw,
  String field,
) {
  if (raw == null) return null;
  return _enumByName(values, raw, field);
}

int? _optionalInt(Object? raw) => raw is int ? raw : null;

int? _optionalPositiveInt(Object? raw, String field) {
  if (raw == null) return null;
  return _positiveInt(raw, field);
}

String _identifier(String raw, String field) {
  final value = raw.trim();
  if (value.isEmpty) {
    throw ArgumentError('$field must be a non-empty string.');
  }
  return value;
}

void _rejectUnknownFields(
  Map<String, Object?> json,
  Set<String> allowed,
  String command,
) {
  for (final key in json.keys) {
    if (!allowed.contains(key)) {
      throw ArgumentError('$command does not accept field "$key".');
    }
  }
}

void _rejectProvidedProposalFields(
  Map<String, Object?> fields,
  Set<String> allowed,
  PoliticalProposalType type,
) {
  for (final key in fields.keys) {
    if (!allowed.contains(key)) {
      throw ArgumentError('$key is not supported for ${type.name} proposals.');
    }
  }
}

// ------------------------------------------------------------------
// Existing game command payloads

final class EndTurnPayload extends GameCommandPayload {
  const EndTurnPayload();

  @override
  GameCommandKind get kind => GameCommandKind.endTurn;

  @override
  Map<String, Object?> toJson() => const <String, Object?>{};

  factory EndTurnPayload.fromJson(Map<String, Object?> json) {
    if (json.isNotEmpty) {
      throw ArgumentError('endTurn takes no additional fields.');
    }
    return const EndTurnPayload();
  }
}

final class ConstructBuildingPayload extends GameCommandPayload {
  const ConstructBuildingPayload({
    required this.settlementId,
    required this.buildingType,
  });

  final String settlementId;
  final BuildingType buildingType;

  @override
  GameCommandKind get kind => GameCommandKind.constructBuilding;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'settlementId': settlementId,
    'buildingType': buildingType.name,
  };

  factory ConstructBuildingPayload.fromJson(Map<String, Object?> json) =>
      ConstructBuildingPayload(
        settlementId: _requiredString(json['settlementId'], 'settlementId'),
        buildingType: _enumByName(
          BuildingType.values,
          json['buildingType'],
          'buildingType',
        ),
      );
}

final class UpgradeBuildingPayload extends GameCommandPayload {
  const UpgradeBuildingPayload({
    required this.settlementId,
    required this.buildingType,
  });

  final String settlementId;
  final BuildingType buildingType;

  @override
  GameCommandKind get kind => GameCommandKind.upgradeBuilding;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'settlementId': settlementId,
    'buildingType': buildingType.name,
  };

  factory UpgradeBuildingPayload.fromJson(Map<String, Object?> json) =>
      UpgradeBuildingPayload(
        settlementId: _requiredString(json['settlementId'], 'settlementId'),
        buildingType: _enumByName(
          BuildingType.values,
          json['buildingType'],
          'buildingType',
        ),
      );
}

// ------------------------------------------------------------------
// Diplomacy command payloads

final class OfferProposalPayload extends GameCommandPayload {
  const OfferProposalPayload({
    required this.targetPlayerId,
    required this.agreementType,
    required this.durationTurns,
    this.resource,
    this.quantity,
  });

  final String targetPlayerId;
  final AgreementType agreementType;
  final int durationTurns;
  final ResourceType? resource;
  final int? quantity;

  @override
  GameCommandKind get kind => GameCommandKind.offerProposal;

  @override
  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'targetPlayerId': targetPlayerId,
      'agreementType': agreementType.name,
      'durationTurns': durationTurns,
    };
    if (resource != null) json['resource'] = resource!.name;
    if (quantity != null) json['quantity'] = quantity;
    return json;
  }

  factory OfferProposalPayload.fromJson(Map<String, Object?> json) {
    final targetPlayerId = _requiredString(
      json['targetPlayerId'],
      'targetPlayerId',
    );
    final agreementType = _enumByName(
      AgreementType.values,
      json['agreementType'],
      'agreementType',
    );
    final duration = _positiveInt(json['durationTurns'], 'durationTurns');
    ResourceType? resource;
    int? quantity;
    if (agreementType == AgreementType.tradeAgreement ||
        agreementType == AgreementType.tribute ||
        agreementType == AgreementType.vassalage) {
      resource = _enumByName(ResourceType.values, json['resource'], 'resource');
      quantity = _positiveInt(json['quantity'], 'quantity');
    }
    return OfferProposalPayload(
      targetPlayerId: targetPlayerId,
      agreementType: agreementType,
      durationTurns: duration,
      resource: resource,
      quantity: quantity,
    );
  }
}

final class AcceptProposalPayload extends GameCommandPayload {
  const AcceptProposalPayload({required this.proposalId});

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.acceptProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory AcceptProposalPayload.fromJson(Map<String, Object?> json) =>
      AcceptProposalPayload(
        proposalId: _requiredString(json['proposalId'], 'proposalId'),
      );
}

final class RejectProposalPayload extends GameCommandPayload {
  const RejectProposalPayload({required this.proposalId});

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.rejectProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory RejectProposalPayload.fromJson(Map<String, Object?> json) =>
      RejectProposalPayload(
        proposalId: _requiredString(json['proposalId'], 'proposalId'),
      );
}

final class WithdrawProposalPayload extends GameCommandPayload {
  const WithdrawProposalPayload({required this.proposalId});

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.withdrawProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory WithdrawProposalPayload.fromJson(Map<String, Object?> json) =>
      WithdrawProposalPayload(
        proposalId: _requiredString(json['proposalId'], 'proposalId'),
      );
}

final class TerminateTreatyPayload extends GameCommandPayload {
  const TerminateTreatyPayload({required this.treatyId});

  final String treatyId;

  @override
  GameCommandKind get kind => GameCommandKind.terminateTreaty;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'treatyId': treatyId};

  factory TerminateTreatyPayload.fromJson(Map<String, Object?> json) =>
      TerminateTreatyPayload(
        treatyId: _requiredString(json['treatyId'], 'treatyId'),
      );
}

// ------------------------------------------------------------------
// Military command payload

final class MilitaryCommandPayload extends GameCommandPayload {
  const MilitaryCommandPayload(this.command);

  final MilitaryCommand command;

  @override
  GameCommandKind get kind => GameCommandKind.military;

  @override
  Map<String, Object?> toJson() => command.toMap();

  factory MilitaryCommandPayload.fromJson(Map<String, Object?> json) {
    return MilitaryCommandPayload(MilitaryCommand.fromMap(json));
  }

  factory MilitaryCommandPayload.fromMap(Map<String, Object?> data) =>
      MilitaryCommandPayload(MilitaryCommand.fromMap(data));
}

// ------------------------------------------------------------------
// Advanced economy command payloads (Milestone 13)

final class MarketBuyPayload extends GameCommandPayload {
  const MarketBuyPayload({
    required this.marketId,
    required this.resource,
    required this.quantity,
  });

  final String marketId;
  final ResourceType resource;
  final int quantity;

  @override
  GameCommandKind get kind => GameCommandKind.marketBuy;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'marketId': marketId,
    'resource': resource.name,
    'quantity': quantity,
  };

  factory MarketBuyPayload.fromJson(Map<String, Object?> json) =>
      MarketBuyPayload(
        marketId: _requiredString(json['marketId'], 'marketId'),
        resource: _enumByName(
          ResourceType.values,
          json['resource'],
          'resource',
        ),
        quantity: _positiveInt(json['quantity'], 'quantity'),
      );
}

final class MarketSellPayload extends GameCommandPayload {
  const MarketSellPayload({
    required this.marketId,
    required this.resource,
    required this.quantity,
  });

  final String marketId;
  final ResourceType resource;
  final int quantity;

  @override
  GameCommandKind get kind => GameCommandKind.marketSell;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'marketId': marketId,
    'resource': resource.name,
    'quantity': quantity,
  };

  factory MarketSellPayload.fromJson(Map<String, Object?> json) =>
      MarketSellPayload(
        marketId: _requiredString(json['marketId'], 'marketId'),
        resource: _enumByName(
          ResourceType.values,
          json['resource'],
          'resource',
        ),
        quantity: _positiveInt(json['quantity'], 'quantity'),
      );
}

final class CreateTradeOfferPayload extends GameCommandPayload {
  const CreateTradeOfferPayload({
    required this.targetPlayerId,
    required this.offeredResource,
    required this.offeredQuantity,
    this.requestedResource,
    this.requestedQuantity,
    this.pricePerUnit,
    required this.expirationTurn,
  });

  final String targetPlayerId;
  final ResourceType offeredResource;
  final int offeredQuantity;
  final ResourceType? requestedResource;
  final int? requestedQuantity;
  final int? pricePerUnit;
  final int expirationTurn;

  @override
  GameCommandKind get kind => GameCommandKind.createTradeOffer;

  @override
  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'targetPlayerId': targetPlayerId,
      'offeredResource': offeredResource.name,
      'offeredQuantity': offeredQuantity,
      'expirationTurn': expirationTurn,
    };
    if (requestedResource != null) {
      json['requestedResource'] = requestedResource!.name;
    }
    if (requestedQuantity != null) {
      json['requestedQuantity'] = requestedQuantity;
    }
    if (pricePerUnit != null) {
      json['pricePerUnit'] = pricePerUnit;
    }
    return json;
  }

  factory CreateTradeOfferPayload.fromJson(Map<String, Object?> json) {
    final targetPlayerId = _requiredString(
      json['targetPlayerId'],
      'targetPlayerId',
    );
    final offeredResource = _enumByName(
      ResourceType.values,
      json['offeredResource'],
      'offeredResource',
    );
    final offeredQuantity = _positiveInt(
      json['offeredQuantity'],
      'offeredQuantity',
    );
    final expirationTurn = _positiveInt(
      json['expirationTurn'],
      'expirationTurn',
    );
    return CreateTradeOfferPayload(
      targetPlayerId: targetPlayerId,
      offeredResource: offeredResource,
      offeredQuantity: offeredQuantity,
      requestedResource: _optionalEnum(
        ResourceType.values,
        json['requestedResource'],
        'requestedResource',
      ),
      requestedQuantity: _optionalInt(json['requestedQuantity']),
      pricePerUnit: _optionalInt(json['pricePerUnit']),
      expirationTurn: expirationTurn,
    );
  }
}

final class AcceptTradeOfferPayload extends GameCommandPayload {
  const AcceptTradeOfferPayload({required this.offerId});

  final String offerId;

  @override
  GameCommandKind get kind => GameCommandKind.acceptTradeOffer;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'offerId': offerId};

  factory AcceptTradeOfferPayload.fromJson(Map<String, Object?> json) =>
      AcceptTradeOfferPayload(
        offerId: _requiredString(json['offerId'], 'offerId'),
      );
}

final class RejectTradeOfferPayload extends GameCommandPayload {
  const RejectTradeOfferPayload({required this.offerId});

  final String offerId;

  @override
  GameCommandKind get kind => GameCommandKind.rejectTradeOffer;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'offerId': offerId};

  factory RejectTradeOfferPayload.fromJson(Map<String, Object?> json) =>
      RejectTradeOfferPayload(
        offerId: _requiredString(json['offerId'], 'offerId'),
      );
}

final class CancelTradeOfferPayload extends GameCommandPayload {
  const CancelTradeOfferPayload({required this.offerId});

  final String offerId;

  @override
  GameCommandKind get kind => GameCommandKind.cancelTradeOffer;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'offerId': offerId};

  factory CancelTradeOfferPayload.fromJson(Map<String, Object?> json) =>
      CancelTradeOfferPayload(
        offerId: _requiredString(json['offerId'], 'offerId'),
      );
}

final class CreateContractPayload extends GameCommandPayload {
  const CreateContractPayload({
    required this.targetPlayerId,
    required this.resource,
    required this.quantity,
    required this.pricePerUnit,
    required this.frequencyTurns,
    required this.durationTurns,
    required this.penaltyCrowns,
    required this.obligor,
  });

  final String targetPlayerId;
  final ResourceType resource;
  final int quantity;
  final int pricePerUnit;
  final int frequencyTurns;
  final int durationTurns;
  final int penaltyCrowns;
  final bool obligor;

  @override
  GameCommandKind get kind => GameCommandKind.createContract;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'targetPlayerId': targetPlayerId,
    'resource': resource.name,
    'quantity': quantity,
    'pricePerUnit': pricePerUnit,
    'frequencyTurns': frequencyTurns,
    'durationTurns': durationTurns,
    'penaltyCrowns': penaltyCrowns,
    'obligor': obligor,
  };

  factory CreateContractPayload.fromJson(
    Map<String, Object?> json,
  ) => CreateContractPayload(
    targetPlayerId: _requiredString(json['targetPlayerId'], 'targetPlayerId'),
    resource: _enumByName(ResourceType.values, json['resource'], 'resource'),
    quantity: _positiveInt(json['quantity'], 'quantity'),
    pricePerUnit: _nonNegativeInt(json['pricePerUnit'], 'pricePerUnit'),
    frequencyTurns: _positiveInt(json['frequencyTurns'], 'frequencyTurns'),
    durationTurns: _positiveInt(json['durationTurns'], 'durationTurns'),
    penaltyCrowns: _nonNegativeInt(json['penaltyCrowns'], 'penaltyCrowns'),
    obligor: _requiredBool(json['obligor'], 'obligor'),
  );
}

final class TerminateContractPayload extends GameCommandPayload {
  const TerminateContractPayload({required this.contractId});

  final String contractId;

  @override
  GameCommandKind get kind => GameCommandKind.terminateContract;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'contractId': contractId};

  factory TerminateContractPayload.fromJson(Map<String, Object?> json) =>
      TerminateContractPayload(
        contractId: _requiredString(json['contractId'], 'contractId'),
      );
}

final class DepositPayload extends GameCommandPayload {
  const DepositPayload({required this.amount});

  final int amount;

  @override
  GameCommandKind get kind => GameCommandKind.deposit;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'amount': amount};

  factory DepositPayload.fromJson(Map<String, Object?> json) =>
      DepositPayload(amount: _nonNegativeInt(json['amount'], 'amount'));
}

final class WithdrawPayload extends GameCommandPayload {
  const WithdrawPayload({required this.amount});

  final int amount;

  @override
  GameCommandKind get kind => GameCommandKind.withdraw;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'amount': amount};

  factory WithdrawPayload.fromJson(Map<String, Object?> json) =>
      WithdrawPayload(amount: _nonNegativeInt(json['amount'], 'amount'));
}

final class CreateLoanPayload extends GameCommandPayload {
  const CreateLoanPayload({
    required this.targetPlayerId,
    required this.amount,
    required this.interestRateBasisPoints,
    required this.dueTurn,
  });

  final String targetPlayerId;
  final int amount;
  final int interestRateBasisPoints;
  final int dueTurn;

  @override
  GameCommandKind get kind => GameCommandKind.createLoan;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'targetPlayerId': targetPlayerId,
    'amount': amount,
    'interestRateBasisPoints': interestRateBasisPoints,
    'dueTurn': dueTurn,
  };

  factory CreateLoanPayload.fromJson(Map<String, Object?> json) =>
      CreateLoanPayload(
        targetPlayerId: _requiredString(
          json['targetPlayerId'],
          'targetPlayerId',
        ),
        amount: _positiveInt(json['amount'], 'amount'),
        interestRateBasisPoints: _nonNegativeInt(
          json['interestRateBasisPoints'],
          'interestRateBasisPoints',
        ),
        dueTurn: _positiveInt(json['dueTurn'], 'dueTurn'),
      );
}

final class RepayLoanPayload extends GameCommandPayload {
  const RepayLoanPayload({required this.loanId, required this.amount});

  final String loanId;
  final int amount;

  @override
  GameCommandKind get kind => GameCommandKind.repayLoan;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'loanId': loanId,
    'amount': amount,
  };

  factory RepayLoanPayload.fromJson(Map<String, Object?> json) =>
      RepayLoanPayload(
        loanId: _requiredString(json['loanId'], 'loanId'),
        amount: _positiveInt(json['amount'], 'amount'),
      );
}

final class RestructureLoanPayload extends GameCommandPayload {
  const RestructureLoanPayload({required this.loanId});

  final String loanId;

  @override
  GameCommandKind get kind => GameCommandKind.restructureLoan;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'loanId': loanId};

  factory RestructureLoanPayload.fromJson(Map<String, Object?> json) =>
      RestructureLoanPayload(loanId: _requiredString(json['loanId'], 'loanId'));
}

final class PledgeCollateralPayload extends GameCommandPayload {
  const PledgeCollateralPayload({
    required this.loanId,
    required this.collateralId,
    required this.collateralType,
    required this.collateralValue,
    required this.securedAmount,
  });

  final String loanId;
  final String collateralId;
  final int collateralType;
  final int collateralValue;
  final int securedAmount;

  @override
  GameCommandKind get kind => GameCommandKind.pledgeCollateral;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'loanId': loanId,
    'collateralId': collateralId,
    'collateralType': collateralType,
    'collateralValue': collateralValue,
    'securedAmount': securedAmount,
  };

  factory PledgeCollateralPayload.fromJson(Map<String, Object?> json) =>
      PledgeCollateralPayload(
        loanId: _requiredString(json['loanId'], 'loanId'),
        collateralId: _requiredString(json['collateralId'], 'collateralId'),
        collateralType: _nonNegativeInt(
          json['collateralType'],
          'collateralType',
        ),
        collateralValue: _nonNegativeInt(
          json['collateralValue'],
          'collateralValue',
        ),
        securedAmount: _nonNegativeInt(json['securedAmount'], 'securedAmount'),
      );
}

final class ReleaseCollateralPayload extends GameCommandPayload {
  const ReleaseCollateralPayload({required this.contractId});

  final String contractId;

  @override
  GameCommandKind get kind => GameCommandKind.releaseCollateral;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'contractId': contractId};

  factory ReleaseCollateralPayload.fromJson(Map<String, Object?> json) =>
      ReleaseCollateralPayload(
        contractId: _requiredString(json['contractId'], 'contractId'),
      );
}

// ------------------------------------------------------------------
// Political command payloads (Milestone 14)

final class EstablishClaimPayload extends GameCommandPayload {
  EstablishClaimPayload({required this.claimType});

  final ClaimType claimType;

  @override
  GameCommandKind get kind => GameCommandKind.establishClaim;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'claimType': claimType.name,
  };

  factory EstablishClaimPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{'claimType'}, 'establishClaim');
    return EstablishClaimPayload(
      claimType: _enumByName(ClaimType.values, json['claimType'], 'claimType'),
    );
  }
}

final class StrengthenClaimPayload extends GameCommandPayload {
  const StrengthenClaimPayload();

  @override
  GameCommandKind get kind => GameCommandKind.strengthenClaim;

  @override
  Map<String, Object?> toJson() => const <String, Object?>{};

  factory StrengthenClaimPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{}, 'strengthenClaim');
    return const StrengthenClaimPayload();
  }
}

final class ChallengeClaimPayload extends GameCommandPayload {
  ChallengeClaimPayload({required String claimId})
    : claimId = _identifier(claimId, 'claimId');

  final String claimId;

  @override
  GameCommandKind get kind => GameCommandKind.challengeClaim;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'claimId': claimId};

  factory ChallengeClaimPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{'claimId'}, 'challengeClaim');
    return ChallengeClaimPayload(
      claimId: _requiredString(json['claimId'], 'claimId'),
    );
  }
}

final class WithdrawClaimPayload extends GameCommandPayload {
  const WithdrawClaimPayload();

  @override
  GameCommandKind get kind => GameCommandKind.withdrawClaim;

  @override
  Map<String, Object?> toJson() => const <String, Object?>{};

  factory WithdrawClaimPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{}, 'withdrawClaim');
    return const WithdrawClaimPayload();
  }
}

final class RequestRecognitionPayload extends GameCommandPayload {
  RequestRecognitionPayload({required String targetPlayerId})
    : targetPlayerId = _identifier(targetPlayerId, 'targetPlayerId');

  final String targetPlayerId;

  @override
  GameCommandKind get kind => GameCommandKind.requestRecognition;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'targetPlayerId': targetPlayerId,
  };

  factory RequestRecognitionPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{
      'targetPlayerId',
    }, 'requestRecognition');
    return RequestRecognitionPayload(
      targetPlayerId: _requiredString(json['targetPlayerId'], 'targetPlayerId'),
    );
  }
}

final class NegotiateCouncilEstatePayload extends GameCommandPayload {
  NegotiateCouncilEstatePayload({
    required this.estateId,
    required String concession,
  }) : concession = _identifier(concession, 'concession');

  final EstateId estateId;
  final String concession;

  @override
  GameCommandKind get kind => GameCommandKind.negotiateCouncilEstate;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'estateId': estateId.name,
    'concession': concession,
  };

  factory NegotiateCouncilEstatePayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{
      'estateId',
      'concession',
    }, 'negotiateCouncilEstate');
    return NegotiateCouncilEstatePayload(
      estateId: _enumByName(EstateId.values, json['estateId'], 'estateId'),
      concession: _requiredString(json['concession'], 'concession'),
    );
  }
}

final class CreatePoliticalProposalPayload extends GameCommandPayload {
  const CreatePoliticalProposalPayload._({
    required this.targetPlayerId,
    required this.proposalType,
    this.influenceOffered,
    this.estateId,
    this.concession,
    this.influenceGranted,
    this.commitment,
    this.supportingClaimantId,
    this.yieldingClaimantId,
    this.terms,
    this.settlement,
    this.expirationTurn,
  });

  factory CreatePoliticalProposalPayload({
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
    final target = _identifier(targetPlayerId, 'targetPlayerId');
    if (expirationTurn != null && expirationTurn < 1) {
      throw ArgumentError('expirationTurn must be a positive integer.');
    }
    final provided = <String, Object?>{
      'influenceOffered': ?influenceOffered,
      'estateId': ?estateId,
      'concession': ?concession,
      'influenceGranted': ?influenceGranted,
      'commitment': ?commitment,
      'supportingClaimantId': ?supportingClaimantId,
      'yieldingClaimantId': ?yieldingClaimantId,
      'terms': ?terms,
      'settlement': ?settlement,
    };
    switch (proposalType) {
      case PoliticalProposalType.recognition:
        _rejectProvidedProposalFields(provided, const <String>{
          'influenceOffered',
        }, proposalType);
        if (influenceOffered == null || influenceOffered < 1) {
          throw ArgumentError('influenceOffered must be a positive integer.');
        }
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          influenceOffered: influenceOffered,
          expirationTurn: expirationTurn,
        );
      case PoliticalProposalType.councilSupport:
        _rejectProvidedProposalFields(provided, const <String>{
          'estateId',
          'concession',
        }, proposalType);
        if (estateId == null) {
          throw ArgumentError('estateId is required for councilSupport.');
        }
        if (concession == null) {
          throw ArgumentError('concession is required for councilSupport.');
        }
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          estateId: estateId,
          concession: _identifier(concession, 'concession'),
          expirationTurn: expirationTurn,
        );
      case PoliticalProposalType.concession:
        _rejectProvidedProposalFields(provided, const <String>{
          'influenceGranted',
          'commitment',
        }, proposalType);
        if (influenceGranted == null || influenceGranted < 1) {
          throw ArgumentError('influenceGranted must be a positive integer.');
        }
        if (commitment == null) {
          throw ArgumentError('commitment is required for concession.');
        }
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          influenceGranted: influenceGranted,
          commitment: _identifier(commitment, 'commitment'),
          expirationTurn: expirationTurn,
        );
      case PoliticalProposalType.successionAgreement:
        _rejectProvidedProposalFields(provided, const <String>{
          'supportingClaimantId',
          'yieldingClaimantId',
          'terms',
        }, proposalType);
        if (supportingClaimantId == null ||
            yieldingClaimantId == null ||
            terms == null) {
          throw ArgumentError(
            'supportingClaimantId, yieldingClaimantId and terms are required '
            'for successionAgreement.',
          );
        }
        final supporting = _identifier(
          supportingClaimantId,
          'supportingClaimantId',
        );
        final yielding = _identifier(yieldingClaimantId, 'yieldingClaimantId');
        if (supporting == yielding) {
          throw ArgumentError(
            'supportingClaimantId and yieldingClaimantId must differ.',
          );
        }
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          supportingClaimantId: supporting,
          yieldingClaimantId: yielding,
          terms: _identifier(terms, 'terms'),
          expirationTurn: expirationTurn,
        );
      case PoliticalProposalType.constitutionalSettlement:
        _rejectProvidedProposalFields(provided, const <String>{
          'estateId',
          'settlement',
        }, proposalType);
        if (estateId == null) {
          throw ArgumentError(
            'estateId is required for constitutionalSettlement.',
          );
        }
        if (settlement == null) {
          throw ArgumentError(
            'settlement is required for constitutionalSettlement.',
          );
        }
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          estateId: estateId,
          settlement: _identifier(settlement, 'settlement'),
          expirationTurn: expirationTurn,
        );
      case PoliticalProposalType.coronation:
        _rejectProvidedProposalFields(provided, const <String>{}, proposalType);
        return CreatePoliticalProposalPayload._(
          targetPlayerId: target,
          proposalType: proposalType,
          expirationTurn: expirationTurn,
        );
    }
  }

  final String targetPlayerId;
  final PoliticalProposalType proposalType;
  final int? influenceOffered;
  final EstateId? estateId;
  final String? concession;
  final int? influenceGranted;
  final String? commitment;
  final String? supportingClaimantId;
  final String? yieldingClaimantId;
  final String? terms;
  final String? settlement;
  final int? expirationTurn;

  @override
  GameCommandKind get kind => GameCommandKind.createPoliticalProposal;

  @override
  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'targetPlayerId': targetPlayerId,
      'proposalType': proposalType.name,
    };
    if (expirationTurn != null) json['expirationTurn'] = expirationTurn;
    switch (proposalType) {
      case PoliticalProposalType.recognition:
        json['influenceOffered'] = influenceOffered;
        break;
      case PoliticalProposalType.councilSupport:
        json['estateId'] = estateId!.name;
        json['concession'] = concession;
        break;
      case PoliticalProposalType.concession:
        json['influenceGranted'] = influenceGranted;
        json['commitment'] = commitment;
        break;
      case PoliticalProposalType.successionAgreement:
        json['supportingClaimantId'] = supportingClaimantId;
        json['yieldingClaimantId'] = yieldingClaimantId;
        json['terms'] = terms;
        break;
      case PoliticalProposalType.constitutionalSettlement:
        json['estateId'] = estateId!.name;
        json['settlement'] = settlement;
        break;
      case PoliticalProposalType.coronation:
        break;
    }
    return json;
  }

  factory CreatePoliticalProposalPayload.fromJson(Map<String, Object?> json) {
    const union = <String>{
      'targetPlayerId',
      'proposalType',
      'expirationTurn',
      'influenceOffered',
      'estateId',
      'concession',
      'influenceGranted',
      'commitment',
      'supportingClaimantId',
      'yieldingClaimantId',
      'terms',
      'settlement',
    };
    _rejectUnknownFields(json, union, 'createPoliticalProposal');
    final type = _enumByName(
      PoliticalProposalType.values,
      json['proposalType'],
      'proposalType',
    );
    final expiration = _optionalPositiveInt(
      json['expirationTurn'],
      'expirationTurn',
    );
    switch (type) {
      case PoliticalProposalType.recognition:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
          'influenceOffered',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          influenceOffered: _positiveInt(
            json['influenceOffered'],
            'influenceOffered',
          ),
          expirationTurn: expiration,
        );
      case PoliticalProposalType.councilSupport:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
          'estateId',
          'concession',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          estateId: _enumByName(EstateId.values, json['estateId'], 'estateId'),
          concession: _requiredString(json['concession'], 'concession'),
          expirationTurn: expiration,
        );
      case PoliticalProposalType.concession:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
          'influenceGranted',
          'commitment',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          influenceGranted: _positiveInt(
            json['influenceGranted'],
            'influenceGranted',
          ),
          commitment: _requiredString(json['commitment'], 'commitment'),
          expirationTurn: expiration,
        );
      case PoliticalProposalType.successionAgreement:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
          'supportingClaimantId',
          'yieldingClaimantId',
          'terms',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          supportingClaimantId: _requiredString(
            json['supportingClaimantId'],
            'supportingClaimantId',
          ),
          yieldingClaimantId: _requiredString(
            json['yieldingClaimantId'],
            'yieldingClaimantId',
          ),
          terms: _requiredString(json['terms'], 'terms'),
          expirationTurn: expiration,
        );
      case PoliticalProposalType.constitutionalSettlement:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
          'estateId',
          'settlement',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          estateId: _enumByName(EstateId.values, json['estateId'], 'estateId'),
          settlement: _requiredString(json['settlement'], 'settlement'),
          expirationTurn: expiration,
        );
      case PoliticalProposalType.coronation:
        _rejectUnknownFields(json, const <String>{
          'targetPlayerId',
          'proposalType',
          'expirationTurn',
        }, 'createPoliticalProposal');
        return CreatePoliticalProposalPayload(
          targetPlayerId: _requiredString(
            json['targetPlayerId'],
            'targetPlayerId',
          ),
          proposalType: type,
          expirationTurn: expiration,
        );
    }
  }
}

final class AcceptPoliticalProposalPayload extends GameCommandPayload {
  AcceptPoliticalProposalPayload({required String proposalId})
    : proposalId = _identifier(proposalId, 'proposalId');

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.acceptPoliticalProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory AcceptPoliticalProposalPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{
      'proposalId',
    }, 'acceptPoliticalProposal');
    return AcceptPoliticalProposalPayload(
      proposalId: _requiredString(json['proposalId'], 'proposalId'),
    );
  }
}

final class RejectPoliticalProposalPayload extends GameCommandPayload {
  RejectPoliticalProposalPayload({required String proposalId})
    : proposalId = _identifier(proposalId, 'proposalId');

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.rejectPoliticalProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory RejectPoliticalProposalPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{
      'proposalId',
    }, 'rejectPoliticalProposal');
    return RejectPoliticalProposalPayload(
      proposalId: _requiredString(json['proposalId'], 'proposalId'),
    );
  }
}

final class WithdrawPoliticalProposalPayload extends GameCommandPayload {
  WithdrawPoliticalProposalPayload({required String proposalId})
    : proposalId = _identifier(proposalId, 'proposalId');

  final String proposalId;

  @override
  GameCommandKind get kind => GameCommandKind.withdrawPoliticalProposal;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'proposalId': proposalId};

  factory WithdrawPoliticalProposalPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{
      'proposalId',
    }, 'withdrawPoliticalProposal');
    return WithdrawPoliticalProposalPayload(
      proposalId: _requiredString(json['proposalId'], 'proposalId'),
    );
  }
}

final class EndorseClaimantPayload extends GameCommandPayload {
  EndorseClaimantPayload({required String claimId})
    : claimId = _identifier(claimId, 'claimId');

  final String claimId;

  @override
  GameCommandKind get kind => GameCommandKind.endorseClaimant;

  @override
  Map<String, Object?> toJson() => <String, Object?>{'claimId': claimId};

  factory EndorseClaimantPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{'claimId'}, 'endorseClaimant');
    return EndorseClaimantPayload(
      claimId: _requiredString(json['claimId'], 'claimId'),
    );
  }
}

final class ProposeSuccessionAgreementPayload extends GameCommandPayload {
  ProposeSuccessionAgreementPayload({
    required String targetPlayerId,
    required String supportingClaimantId,
    required String yieldingClaimantId,
    required String terms,
    this.expirationTurn,
  }) : targetPlayerId = _identifier(targetPlayerId, 'targetPlayerId'),
       supportingClaimantId = _identifier(
         supportingClaimantId,
         'supportingClaimantId',
       ),
       yieldingClaimantId = _identifier(
         yieldingClaimantId,
         'yieldingClaimantId',
       ),
       terms = _identifier(terms, 'terms') {
    if (this.supportingClaimantId == this.yieldingClaimantId) {
      throw ArgumentError(
        'supportingClaimantId and yieldingClaimantId must differ.',
      );
    }
    if (expirationTurn != null && expirationTurn! < 1) {
      throw ArgumentError('expirationTurn must be a positive integer.');
    }
  }

  final String targetPlayerId;
  final String supportingClaimantId;
  final String yieldingClaimantId;
  final String terms;
  final int? expirationTurn;

  @override
  GameCommandKind get kind => GameCommandKind.proposeSuccessionAgreement;

  @override
  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'targetPlayerId': targetPlayerId,
      'supportingClaimantId': supportingClaimantId,
      'yieldingClaimantId': yieldingClaimantId,
      'terms': terms,
    };
    if (expirationTurn != null) json['expirationTurn'] = expirationTurn;
    return json;
  }

  factory ProposeSuccessionAgreementPayload.fromJson(
    Map<String, Object?> json,
  ) {
    _rejectUnknownFields(json, const <String>{
      'targetPlayerId',
      'supportingClaimantId',
      'yieldingClaimantId',
      'terms',
      'expirationTurn',
    }, 'proposeSuccessionAgreement');
    return ProposeSuccessionAgreementPayload(
      targetPlayerId: _requiredString(json['targetPlayerId'], 'targetPlayerId'),
      supportingClaimantId: _requiredString(
        json['supportingClaimantId'],
        'supportingClaimantId',
      ),
      yieldingClaimantId: _requiredString(
        json['yieldingClaimantId'],
        'yieldingClaimantId',
      ),
      terms: _requiredString(json['terms'], 'terms'),
      expirationTurn: _optionalPositiveInt(
        json['expirationTurn'],
        'expirationTurn',
      ),
    );
  }
}

final class AttemptRestorationPayload extends GameCommandPayload {
  const AttemptRestorationPayload();

  @override
  GameCommandKind get kind => GameCommandKind.attemptRestoration;

  @override
  Map<String, Object?> toJson() => const <String, Object?>{};

  factory AttemptRestorationPayload.fromJson(Map<String, Object?> json) {
    _rejectUnknownFields(json, const <String>{}, 'attemptRestoration');
    return const AttemptRestorationPayload();
  }
}

/// The gameplay actions supported by [GameCommandRequest].
enum GameCommandKind {
  constructBuilding,
  upgradeBuilding,
  endTurn,
  offerProposal,
  acceptProposal,
  rejectProposal,
  withdrawProposal,
  terminateTreaty,
  military,
  // ------------------------------------------------------------------
  // Advanced economy (Milestone 13)
  marketBuy,
  marketSell,
  createTradeOffer,
  acceptTradeOffer,
  rejectTradeOffer,
  cancelTradeOffer,
  createContract,
  terminateContract,
  deposit,
  withdraw,
  createLoan,
  repayLoan,
  restructureLoan,
  pledgeCollateral,
  releaseCollateral,
  // ------------------------------------------------------------------
  // Political (Milestone 14)
  establishClaim,
  strengthenClaim,
  challengeClaim,
  withdrawClaim,
  requestRecognition,
  negotiateCouncilEstate,
  createPoliticalProposal,
  acceptPoliticalProposal,
  rejectPoliticalProposal,
  withdrawPoliticalProposal,
  endorseClaimant,
  proposeSuccessionAgreement,
  attemptRestoration,
}

/// Event emitted by a host or client networking session. Sessions expose a
/// broadcast stream so both lobby and game controllers can listen safely.
sealed class MultiplayerEvent {
  const MultiplayerEvent();
}

/// The host accepted a client's hello and assigned it a server-controlled id.
final class ClientWelcomeEvent extends MultiplayerEvent {
  const ClientWelcomeEvent({required this.playerId, required this.lobbyState});

  final String playerId;
  final LobbyState lobbyState;
}

/// The authoritative waiting-lobby snapshot changed.
final class LobbyUpdatedEvent extends MultiplayerEvent {
  const LobbyUpdatedEvent(this.lobbyState);

  final LobbyState lobbyState;
}

/// The host started the game; carries the started lobby and initial state.
final class GameStartedEvent extends MultiplayerEvent {
  const GameStartedEvent({required this.lobbyState, required this.gameState});

  final LobbyState lobbyState;
  final GameState gameState;
}

/// The authoritative game state changed after an accepted command.
final class GameUpdatedEvent extends MultiplayerEvent {
  const GameUpdatedEvent(this.gameState);

  final GameState gameState;
}

/// A connection-level or protocol error not tied to a specific request.
final class MultiplayerErrorEvent extends MultiplayerEvent {
  const MultiplayerErrorEvent(this.error);

  final NetworkError error;
}

/// The session ended, either by the host closing it or by a lost connection.
final class SessionEndedEvent extends MultiplayerEvent {
  const SessionEndedEvent({
    required this.message,
    required this.byHost,
    required this.connectionLost,
  });

  final String message;
  final bool byHost;
  final bool connectionLost;
}

/// Player-hosted authoritative session running on the host machine.
///
/// The host player is an ordinary lobby/game participant; every remote request
/// is authenticated against the connection that sent it.
abstract class MultiplayerHostSession {
  LobbyState get lobbyState;
  GameState? get gameState;
  String get localPlayerId;
  bool get isRunning;
  int? get port;
  List<String> get addresses;
  Stream<MultiplayerEvent> get events;

  /// Binds the TCP server and exposes its connection information.
  Future<MultiplayerOperationResult> start();

  Future<MultiplayerOperationResult> assignFaction(
    String actorId,
    FactionId factionId,
  );

  Future<MultiplayerOperationResult> setReady(String actorId, bool ready);

  Future<MultiplayerOperationResult> updateSettings(
    String actorId,
    LobbySettings settings,
  );

  Future<MultiplayerOperationResult> removePlayer(
    String actorId,
    String playerId,
  );

  Future<MultiplayerGameStartResult> startGame(String actorId);

  Future<MultiplayerOperationResult> closeLobby(String actorId);

  Future<MultiplayerOperationResult> submitGameCommand(
    String actorId,
    GameCommandRequest request,
  );

  /// Stops accepting connections, notifies clients and releases resources.
  Future<void> dispose();
}

/// Connection from one remote PC to a player-hosted LAN lobby.
abstract class MultiplayerClientSession {
  String? get localPlayerId;
  LobbyState? get lobbyState;
  GameState? get gameState;
  bool get isConnected;
  String? get remoteHost;
  int? get remotePort;
  Stream<MultiplayerEvent> get events;

  Future<MultiplayerOperationResult> connect({
    required String host,
    required int port,
    required String displayName,
  });

  Future<MultiplayerOperationResult> assignFaction(FactionId factionId);

  Future<MultiplayerOperationResult> setReady(bool ready);

  Future<MultiplayerOperationResult> submitGameCommand(
    GameCommandRequest request,
  );

  Future<void> disconnect();

  Future<void> dispose();
}

/// Transport factory injected at the app composition root.
///
/// Features depend only on these contracts; the concrete TCP implementation
/// lives in `lib/infrastructure/networking/`.
abstract class MultiplayerSessionFactory {
  MultiplayerHostSession createHost({
    required LobbyCreationConfig config,
    int port = defaultLanPort,
  });

  MultiplayerClientSession createClient();
}

/// Composition-root registry that supplies the concrete transport factory to
/// feature controllers without letting features import infrastructure.
abstract final class MultiplayerSessions {
  static MultiplayerSessionFactory? _factory;

  /// Registers [factory] as the active transport factory.
  static void register(MultiplayerSessionFactory factory) {
    _factory = factory;
  }

  /// Registers [factory] only if no factory has been registered yet.
  static void registerIfAbsent(MultiplayerSessionFactory Function() factory) {
    _factory ??= factory();
  }

  /// The active transport factory.
  static MultiplayerSessionFactory get factory {
    final factory = _factory;
    if (factory == null) {
      throw StateError(
        'No multiplayer session factory has been registered. Register the '
        'TCP factory at the app composition root.',
      );
    }
    return factory;
  }

  /// Clears the registered factory (used by tests).
  static void reset() {
    _factory = null;
  }
}
