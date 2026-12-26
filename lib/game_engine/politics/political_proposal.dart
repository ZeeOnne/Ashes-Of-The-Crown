import 'council_of_aetherion.dart';

/// Kinds of political proposals that rulers can negotiate.
enum PoliticalProposalType {
  recognition,
  councilSupport,
  concession,
  successionAgreement,
  constitutionalSettlement,
  coronation,
}

/// Lifecycle status of a political proposal.
enum PoliticalProposalStatus { pending, accepted, rejected, withdrawn, expired }

/// Sealed terms for a political proposal. Each proposal type carries only the
/// fields it needs, mirroring the existing diplomatic `TreatyTerms`.
sealed class PoliticalProposalTerms {
  const PoliticalProposalTerms();

  PoliticalProposalType get type;
}

/// Recognition requested from another ruler or qualifying institution.
class RecognitionTerms extends PoliticalProposalTerms {
  const RecognitionTerms({
    required this.targetPlayerId,
    required this.influenceOffered,
  });

  final String targetPlayerId;

  /// Influence (IN currency) offered in exchange for recognition.
  final int influenceOffered;

  @override
  PoliticalProposalType get type => PoliticalProposalType.recognition;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecognitionTerms &&
        other.targetPlayerId == targetPlayerId &&
        other.influenceOffered == influenceOffered;
  }

  @override
  int get hashCode => Object.hash(targetPlayerId, influenceOffered);
}

/// A request for a council estate's backing of a claimant.
class CouncilSupportTerms extends PoliticalProposalTerms {
  const CouncilSupportTerms({
    required this.estateId,
    required this.claimantId,
    required this.concession,
  });

  final EstateId estateId;
  final String claimantId;

  /// Concession offered to the estate in exchange for support.
  final String concession;

  @override
  PoliticalProposalType get type => PoliticalProposalType.councilSupport;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CouncilSupportTerms &&
        other.estateId == estateId &&
        other.claimantId == claimantId &&
        other.concession == concession;
  }

  @override
  int get hashCode => Object.hash(estateId, claimantId, concession);
}

/// A concession offered to another ruler or estate to secure goodwill.
class ConcessionTerms extends PoliticalProposalTerms {
  const ConcessionTerms({
    required this.targetPlayerId,
    required this.influenceGranted,
    required this.commitment,
  });

  final String targetPlayerId;
  final int influenceGranted;
  final String commitment;

  @override
  PoliticalProposalType get type => PoliticalProposalType.concession;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConcessionTerms &&
        other.targetPlayerId == targetPlayerId &&
        other.influenceGranted == influenceGranted &&
        other.commitment == commitment;
  }

  @override
  int get hashCode => Object.hash(targetPlayerId, influenceGranted, commitment);
}

/// A negotiated succession settlement between two claimants.
class SuccessionAgreementTerms extends PoliticalProposalTerms {
  const SuccessionAgreementTerms({
    required this.otherClaimantId,
    required this.supportingClaimantId,
    required this.yieldingClaimantId,
    required this.terms,
  });

  final String otherClaimantId;

  /// Claimant who pledges support to the other.
  final String supportingClaimantId;

  /// Claimant who yields their claim in the settlement.
  final String yieldingClaimantId;
  final String terms;

  @override
  PoliticalProposalType get type => PoliticalProposalType.successionAgreement;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SuccessionAgreementTerms &&
        other.otherClaimantId == otherClaimantId &&
        other.supportingClaimantId == supportingClaimantId &&
        other.yieldingClaimantId == yieldingClaimantId &&
        other.terms == terms;
  }

  @override
  int get hashCode => Object.hash(
    otherClaimantId,
    supportingClaimantId,
    yieldingClaimantId,
    terms,
  );
}

/// A proposed constitutional settlement for the restored kingdom.
class ConstitutionalSettlementTerms extends PoliticalProposalTerms {
  const ConstitutionalSettlementTerms({
    required this.estateId,
    required this.settlement,
  });

  final EstateId estateId;
  final String settlement;

  @override
  PoliticalProposalType get type =>
      PoliticalProposalType.constitutionalSettlement;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConstitutionalSettlementTerms &&
        other.estateId == estateId &&
        other.settlement == settlement;
  }

  @override
  int get hashCode => Object.hash(estateId, settlement);
}

/// A request to organize and validate a coronation.
class CoronationTerms extends PoliticalProposalTerms {
  const CoronationTerms();

  @override
  PoliticalProposalType get type => PoliticalProposalType.coronation;

  @override
  bool operator ==(Object other) => other is CoronationTerms;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// A political proposal between rulers, or between a ruler and the council.
///
/// Proposals support creation, acceptance, rejection, withdrawal, and
/// expiration. The engine owns lifecycle transitions; clients submit intent
/// only.
class PoliticalProposal {
  const PoliticalProposal({
    required this.id,
    required this.proposerId,
    required this.receiverId,
    required this.type,
    required this.terms,
    required this.status,
    required this.createdTurn,
    this.expirationTurn,
    this.acceptedTurn,
    this.resolvedBy,
    this.resolutionMessage,
  });

  final String id;
  final String proposerId;
  final String receiverId;
  final PoliticalProposalType type;
  final PoliticalProposalTerms terms;
  final PoliticalProposalStatus status;

  final int createdTurn;
  final int? expirationTurn;
  final int? acceptedTurn;
  final String? resolvedBy;
  final String? resolutionMessage;

  bool get isPending => status == PoliticalProposalStatus.pending;

  /// Whether the proposal has passed its expiration turn, if one is set.
  bool isExpiredAt(int currentTurn) =>
      expirationTurn != null && currentTurn >= expirationTurn!;

  PoliticalProposal copyWith({
    String? id,
    String? proposerId,
    String? receiverId,
    PoliticalProposalType? type,
    PoliticalProposalTerms? terms,
    PoliticalProposalStatus? status,
    int? createdTurn,
    int? expirationTurn,
    int? acceptedTurn,
    String? resolvedBy,
    String? resolutionMessage,
  }) {
    return PoliticalProposal(
      id: id ?? this.id,
      proposerId: proposerId ?? this.proposerId,
      receiverId: receiverId ?? this.receiverId,
      type: type ?? this.type,
      terms: terms ?? this.terms,
      status: status ?? this.status,
      createdTurn: createdTurn ?? this.createdTurn,
      expirationTurn: expirationTurn ?? this.expirationTurn,
      acceptedTurn: acceptedTurn ?? this.acceptedTurn,
      resolvedBy: resolvedBy ?? this.resolvedBy,
      resolutionMessage: resolutionMessage ?? this.resolutionMessage,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalProposal &&
        other.id == id &&
        other.proposerId == proposerId &&
        other.receiverId == receiverId &&
        other.type == type &&
        other.terms == terms &&
        other.status == status &&
        other.createdTurn == createdTurn &&
        other.expirationTurn == expirationTurn &&
        other.acceptedTurn == acceptedTurn &&
        other.resolvedBy == resolvedBy &&
        other.resolutionMessage == resolutionMessage;
  }

  @override
  int get hashCode => Object.hash(
    id,
    proposerId,
    receiverId,
    type,
    terms,
    status,
    createdTurn,
    expirationTurn,
    acceptedTurn,
    resolvedBy,
    resolutionMessage,
  );

  @override
  String toString() =>
      'PoliticalProposal($id, ${type.name}, ${status.name}, by $proposerId)';
}
