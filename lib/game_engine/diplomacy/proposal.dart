import 'treaty.dart';

/// Status of a diplomatic proposal throughout its lifecycle.
enum ProposalStatus {
  /// The proposal is live and may be accepted, rejected or withdrawn.
  pending,

  /// The receiver accepted; a treaty was activated.
  accepted,

  /// The receiver rejected.
  rejected,

  /// The proposer withdrew before the receiver acted.
  withdrawn,

  /// The expiration turn passed without a response.
  expired,
}

/// Kind of agreement a proposal can establish.
enum AgreementType {
  alliance,
  nonAggressionPact,
  tradeAgreement,
  tribute,
  vassalage,
}

/// A diplomatic proposal from one player to another.
///
/// Only the [receiverId] may accept or reject; only the [proposerId] may
/// withdraw. [expirationTurn] is optional: when omitted the proposal lives
/// until acted on or until the game ends.
class Proposal {
  const Proposal({
    required this.id,
    required this.proposerId,
    required this.receiverId,
    required this.agreementType,
    required this.terms,
    required this.createdTurn,
    this.expirationTurn,
    this.status = ProposalStatus.pending,
  });

  /// Unique identifier within the game.
  final String id;

  /// Player who submitted the proposal.
  final String proposerId;

  /// Player who may accept or reject.
  final String receiverId;

  /// Type of agreement being offered.
  final AgreementType agreementType;

  /// Agreement terms, validated against [agreementType].
  final TreatyTerms terms;

  /// Turn on which the proposal was created.
  final int createdTurn;

  /// Turn after which the proposal is no longer valid, if any.
  final int? expirationTurn;

  /// Current lifecycle status.
  final ProposalStatus status;

  /// Whether the proposal may still be acted on.
  bool get isPending => status == ProposalStatus.pending;

  /// Whether the proposal has passed its expiration turn, if one is set.
  bool isExpiredAt(int currentTurn) =>
      expirationTurn != null && currentTurn >= expirationTurn!;

  Proposal copyWith({
    String? id,
    String? proposerId,
    String? receiverId,
    AgreementType? agreementType,
    TreatyTerms? terms,
    int? createdTurn,
    int? expirationTurn,
    ProposalStatus? status,
  }) {
    return Proposal(
      id: id ?? this.id,
      proposerId: proposerId ?? this.proposerId,
      receiverId: receiverId ?? this.receiverId,
      agreementType: agreementType ?? this.agreementType,
      terms: terms ?? this.terms,
      createdTurn: createdTurn ?? this.createdTurn,
      expirationTurn: expirationTurn ?? this.expirationTurn,
      status: status ?? this.status,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Proposal &&
        other.id == id &&
        other.proposerId == proposerId &&
        other.receiverId == receiverId &&
        other.agreementType == agreementType &&
        other.terms == terms &&
        other.createdTurn == createdTurn &&
        other.expirationTurn == expirationTurn &&
        other.status == status;
  }

  @override
  int get hashCode => Object.hash(
    id,
    proposerId,
    receiverId,
    agreementType,
    terms,
    createdTurn,
    expirationTurn,
    status,
  );

  @override
  String toString() =>
      'Proposal($id, $proposerId -> $receiverId, ${agreementType.name}, '
      'status: ${status.name})';
}
