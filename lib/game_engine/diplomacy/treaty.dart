import '../resources/resource_type.dart';

/// The kind of an active or historical diplomatic treaty.
enum TreatyType {
  alliance,
  nonAggressionPact,
  tradeAgreement,
  tribute,
  vassalage,
}

/// Terms of a diplomatic agreement.
///
/// Concrete subclasses carry the type-specific fields. [type] reports the
/// [TreatyType] this terms instance belongs to.
sealed class TreatyTerms {
  /// The treaty type this terms instance describes.
  TreatyType get type;

  const TreatyTerms();
}

/// Terms of an [TreatyType.alliance]: a formal alliance for a set duration.
class AllianceTerms extends TreatyTerms {
  const AllianceTerms(this.durationTurns);

  /// Number of turns the alliance remains in force.
  final int durationTurns;

  @override
  TreatyType get type => TreatyType.alliance;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AllianceTerms && other.durationTurns == durationTurns;
  }

  @override
  int get hashCode => Object.hash(type, durationTurns);

  @override
  String toString() => 'AllianceTerms(durationTurns: $durationTurns)';
}

/// Terms of a [TreatyType.nonAggressionPact]: signatories may not initiate
/// hostile military action against each other for a set duration.
class NonAggressionTerms extends TreatyTerms {
  const NonAggressionTerms(this.durationTurns);

  /// Number of turns the pact remains in force.
  final int durationTurns;

  @override
  TreatyType get type => TreatyType.nonAggressionPact;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NonAggressionTerms && other.durationTurns == durationTurns;
  }

  @override
  int get hashCode => Object.hash(type, durationTurns);

  @override
  String toString() => 'NonAggressionTerms(durationTurns: $durationTurns)';
}

/// Terms of a [TreatyType.tradeAgreement]: recurring resource delivery from
/// [payerId] to [recipientId], [quantity] units per turn for [durationTurns].
class TradeTerms extends TreatyTerms {
  const TradeTerms({
    required this.payerId,
    required this.recipientId,
    required this.resource,
    required this.quantity,
  });

  /// Player who pays the resource each turn.
  final String payerId;

  /// Player who receives the resource each turn.
  final String recipientId;

  /// Resource being exchanged.
  final ResourceType resource;

  /// Units delivered per turn.
  final int quantity;

  @override
  TreatyType get type => TreatyType.tradeAgreement;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TradeTerms &&
        other.payerId == payerId &&
        other.recipientId == recipientId &&
        other.resource == resource &&
        other.quantity == quantity;
  }

  @override
  int get hashCode =>
      Object.hash(type, payerId, recipientId, resource, quantity);

  @override
  String toString() =>
      'TradeTerms(payer: $payerId, recipient: $recipientId, ${resource.code}: '
      '$quantity/turn)';
}

/// Terms of a [TreatyType.tribute]: recurring payment from [payerId] to
/// [recipientId].
class TributeTerms extends TreatyTerms {
  const TributeTerms({
    required this.payerId,
    required this.recipientId,
    required this.resource,
    required this.amount,
  });

  /// Player who pays the tribute each turn.
  final String payerId;

  /// Player who receives the tribute each turn.
  final String recipientId;

  /// Resource paid as tribute.
  final ResourceType resource;

  /// Units paid per turn.
  final int amount;

  @override
  TreatyType get type => TreatyType.tribute;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TributeTerms &&
        other.payerId == payerId &&
        other.recipientId == recipientId &&
        other.resource == resource &&
        other.amount == amount;
  }

  @override
  int get hashCode => Object.hash(type, payerId, recipientId, resource, amount);

  @override
  String toString() =>
      'TributeTerms(payer: $payerId, recipient: $recipientId, ${resource.code}: '
      '$amount/turn)';
}

/// Terms of a [TreatyType.vassalage]: [vassalId] owes [overlordId] a recurring
/// tribute. A vassal may have only one overlord at a time.
class VassalageTerms extends TreatyTerms {
  const VassalageTerms({
    required this.vassalId,
    required this.overlordId,
    required this.tributeResource,
    required this.tributeAmount,
  });

  /// The subordinate ruler.
  final String vassalId;

  /// The overlord to whom tribute is owed.
  final String overlordId;

  /// Resource paid as vassal tribute.
  final ResourceType tributeResource;

  /// Units paid per turn.
  final int tributeAmount;

  @override
  TreatyType get type => TreatyType.vassalage;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VassalageTerms &&
        other.vassalId == vassalId &&
        other.overlordId == overlordId &&
        other.tributeResource == tributeResource &&
        other.tributeAmount == tributeAmount;
  }

  @override
  int get hashCode =>
      Object.hash(type, vassalId, overlordId, tributeResource, tributeAmount);

  @override
  String toString() =>
      'VassalageTerms(vassal: $vassalId, overlord: $overlordId, '
      '${tributeResource.code}: $tributeAmount/turn)';
}

/// An active diplomatic treaty between two players.
///
/// Treaties are symmetric: both [playerA] and [playerB] are signatories and
/// both observe the same terms. [expirationTurn] is `activatedTurn + duration`
/// and the treaty lapses at the end of that turn.
class Treaty {
  const Treaty({
    required this.id,
    required this.playerA,
    required this.playerB,
    required this.type,
    required this.activatedTurn,
    required this.expirationTurn,
    required this.terms,
    this.active = true,
  });

  /// Unique identifier within the game.
  final String id;

  /// Lexicographically smaller signatory id.
  final String playerA;

  /// Lexicographically larger signatory id.
  final String playerB;

  /// Type of treaty.
  final TreatyType type;

  /// Turn on which the treaty was activated.
  final int activatedTurn;

  /// Turn at the end of which the treaty lapses.
  final int expirationTurn;

  /// Treaty terms.
  final TreatyTerms terms;

  /// Whether the treaty is currently in force.
  final bool active;

  /// Canonical key for the unordered signatory pair.
  String get pairKey => '$playerA:$playerB';

  /// Whether the treaty is in force at [currentTurn].
  bool isActiveAt(int currentTurn) => active && currentTurn < expirationTurn;

  Treaty copyWith({
    String? id,
    String? playerA,
    String? playerB,
    TreatyType? type,
    int? activatedTurn,
    int? expirationTurn,
    TreatyTerms? terms,
    bool? active,
  }) {
    return Treaty(
      id: id ?? this.id,
      playerA: playerA ?? this.playerA,
      playerB: playerB ?? this.playerB,
      type: type ?? this.type,
      activatedTurn: activatedTurn ?? this.activatedTurn,
      expirationTurn: expirationTurn ?? this.expirationTurn,
      terms: terms ?? this.terms,
      active: active ?? this.active,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Treaty &&
        other.id == id &&
        other.playerA == playerA &&
        other.playerB == playerB &&
        other.type == type &&
        other.activatedTurn == activatedTurn &&
        other.expirationTurn == expirationTurn &&
        other.terms == terms &&
        other.active == active;
  }

  @override
  int get hashCode => Object.hash(
    id,
    playerA,
    playerB,
    type,
    activatedTurn,
    expirationTurn,
    terms,
    active,
  );

  @override
  String toString() =>
      'Treaty($id, $playerA <-> $playerB, ${type.name}, active: $active, '
      'expires: $expirationTurn)';
}
