/// The five estates that make up the Council of Aetherion.
enum EstateId {
  nobility,
  merchantHouses,
  clergy,
  militaryCommand,
  regionalGovernors;

  static const List<EstateId> valuesInOrder = EstateId.values;
}

/// One estate of the Council of Aetherion.
///
/// Each estate carries a political weight ([influence]), a satisfaction level
/// ([satisfaction], 0..100), and the support it currently extends to each
/// claimant ([support], claimant id -> support 0..100). Grievances record why
/// an estate is dissatisfied and what would restore its favour.
class CouncilEstate {
  const CouncilEstate({
    required this.id,
    required this.name,
    required this.influence,
    required this.satisfaction,
    this.support = const {},
    this.grievances = const [],
  });

  final EstateId id;
  final String name;

  /// Political weight of this estate in council decisions (0..100).
  final int influence;

  /// How satisfied the estate is with the current political order (0..100).
  /// Lower values mean more grievances and less reliable support.
  final int satisfaction;

  /// Support each estate extends to each claimant (0..100 per claimant).
  final Map<String, int> support;

  /// Outstanding grievances against the ruling order.
  final List<String> grievances;

  /// Support this estate extends to [claimantId], or 0 when none recorded.
  int supportFor(String claimantId) => support[claimantId] ?? 0;

  CouncilEstate copyWith({
    EstateId? id,
    String? name,
    int? influence,
    int? satisfaction,
    Map<String, int>? support,
    List<String>? grievances,
  }) {
    return CouncilEstate(
      id: id ?? this.id,
      name: name ?? this.name,
      influence: influence ?? this.influence,
      satisfaction: satisfaction ?? this.satisfaction,
      support: support ?? this.support,
      grievances: grievances ?? this.grievances,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CouncilEstate &&
        other.id == id &&
        other.name == name &&
        other.influence == influence &&
        other.satisfaction == satisfaction &&
        mapEquals(other.support, support) &&
        listEquals(other.grievances, grievances);
  }

  @override
  int get hashCode =>
      Object.hash(id, name, influence, satisfaction, support, grievances);

  @override
  String toString() => 'CouncilEstate(${id.name}, influence: $influence)';
}

/// Snapshot of the council's support for one claimant.
class PoliticalSupport {
  const PoliticalSupport({
    required this.claimantId,
    required this.estateSupport,
    required this.weightedSupport,
    required this.endorsed,
  });

  final String claimantId;

  /// Support per estate (estate id -> 0..100).
  final Map<EstateId, int> estateSupport;

  /// Influence-weighted support across the whole council (0..100).
  final int weightedSupport;

  /// Whether the council formally endorses this claimant.
  final bool endorsed;

  /// Support from a specific estate, or 0 when none recorded.
  int supportFrom(EstateId estate) => estateSupport[estate] ?? 0;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalSupport &&
        other.claimantId == claimantId &&
        other.estateSupport.length == estateSupport.length &&
        other.estateSupport.entries.every((e) => estateSupport[e.key] == e.value) &&
        other.weightedSupport == weightedSupport &&
        other.endorsed == endorsed;
  }

  @override
  int get hashCode =>
      Object.hash(claimantId, estateSupport, weightedSupport, endorsed);

  @override
  String toString() =>
      'PoliticalSupport($claimantId, weighted: $weightedSupport, endorsed: $endorsed)';
}

/// Threshold (out of 100) of weighted council support required to endorse a
/// claimant and back a restoration.
const int councilEndorsementThreshold = 60;

/// Minimum satisfaction an estate must have before it will consider backing a
/// claimant.
const int estateMinSatisfactionForSupport = 40;

bool mapEquals(Map<String, int> a, Map<String, int> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

bool listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool setEquals(Set<String> a, Set<String> b) {
  if (a.length != b.length) return false;
  return a.every((e) => b.contains(e));
}

bool listEqualsAny<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
