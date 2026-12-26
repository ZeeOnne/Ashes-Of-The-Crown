import 'diplomatic_event.dart';
import 'diplomatic_relation.dart';
import 'proposal.dart';
import 'treaty.dart';
import '../internal/equality.dart';

/// The complete diplomatic state of a game, part of the authoritative
/// [GameState].
///
/// Relations cover every unordered player pair. Proposals are pending or
/// resolved offers. Treaties are active or lapsed agreements. History is the
/// append-only log of every diplomatic event.
class DiplomacyState {
  const DiplomacyState({
    this.relations = const <DiplomaticRelation>[],
    this.proposals = const <Proposal>[],
    this.treaties = const <Treaty>[],
    this.history = const <DiplomaticEvent>[],
  });

  /// One relation per unordered player pair.
  final List<DiplomaticRelation> relations;

  /// All proposals, including resolved ones (accepted/rejected/withdrawn/
  /// expired).
  final List<Proposal> proposals;

  /// All treaties, including lapsed ones.
  final List<Treaty> treaties;

  /// Append-only diplomatic event log.
  final List<DiplomaticEvent> history;

  /// The relation between [a] and [b], or `null` if none has been created.
  DiplomaticRelation? relationBetween(String a, String b) {
    final key = _pairKey(a, b);
    for (final relation in relations) {
      if (relation.pairKey == key) return relation;
    }
    return null;
  }

  /// Active treaties between [a] and [b].
  List<Treaty> activeTreatiesBetween(String a, String b) {
    final key = _pairKey(a, b);
    return treaties.where((t) => t.pairKey == key && t.active).toList();
  }

  /// Pending proposals between [a] and [b] (in either direction).
  List<Proposal> pendingProposalsBetween(String a, String b) {
    final key = _pairKey(a, b);
    return proposals
        .where((p) => p.pairKeyForPlayers == key && p.isPending)
        .toList();
  }

  /// Active treaty of [type] between [a] and [b], if any.
  Treaty? activeTreatyBetween(String a, String b, TreatyType type) {
    for (final treaty in activeTreatiesBetween(a, b)) {
      if (treaty.type == type) return treaty;
    }
    return null;
  }

  /// Whether [player] has an active vassalage treaty in which they are the
  /// overlord (and thus already has a vassal).
  bool hasVassal(String player) {
    return treaties.any(
      (t) =>
          t.active &&
          t.type == TreatyType.vassalage &&
          (t.terms as VassalageTerms).overlordId == player,
    );
  }

  /// Whether [player] is already a vassal under an active vassalage treaty.
  bool isVassal(String player) {
    return treaties.any(
      (t) =>
          t.active &&
          t.type == TreatyType.vassalage &&
          (t.terms as VassalageTerms).vassalId == player,
    );
  }

  /// Active tribute/trade obligations where [player] is the payer, for round
  /// resolution.
  List<Treaty> recurringObligationsPayableBy(String player) {
    return treaties.where((t) {
      if (!t.active) return false;
      final terms = t.terms;
      if (terms is TradeTerms) return terms.payerId == player;
      if (terms is TributeTerms) return terms.payerId == player;
      if (terms is VassalageTerms) return terms.vassalId == player;
      return false;
    }).toList();
  }

  DiplomacyState copyWith({
    List<DiplomaticRelation>? relations,
    List<Proposal>? proposals,
    List<Treaty>? treaties,
    List<DiplomaticEvent>? history,
  }) {
    return DiplomacyState(
      relations: relations ?? this.relations,
      proposals: proposals ?? this.proposals,
      treaties: treaties ?? this.treaties,
      history: history ?? this.history,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DiplomacyState &&
        listEquals(other.relations, relations) &&
        listEquals(other.proposals, proposals) &&
        listEquals(other.treaties, treaties) &&
        listEquals(other.history, history);
  }

  @override
  int get hashCode => Object.hashAll([
    Object.hashAll(relations),
    Object.hashAll(proposals),
    Object.hashAll(treaties),
    Object.hashAll(history),
  ]);

  @override
  String toString() =>
      'DiplomacyState(relations: ${relations.length}, proposals: '
      '${proposals.length}, treaties: ${treaties.length}, history: '
      '${history.length})';
}

String _pairKey(String a, String b) {
  final ordered = [a, b]..sort();
  return '${ordered[0]}:${ordered[1]}';
}

/// Extension exposing the unordered player-pair key on a proposal.
extension ProposalPairKey on Proposal {
  String get pairKeyForPlayers {
    final ordered = [proposerId, receiverId]..sort();
    return '${ordered[0]}:${ordered[1]}';
  }
}
