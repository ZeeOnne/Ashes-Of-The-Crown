import 'council_of_aetherion.dart';
import 'crown_claim.dart';
import 'legitimacy.dart';
import 'political_event.dart';
import 'political_profile.dart';
import 'political_proposal.dart';
import '../game/player_state.dart';

/// Stage of the multi-stage Restoration of the Crown.
enum RestorationStage {
  /// No restoration attempt is underway.
  none,

  /// Restoration begun: claim established and legitimacy sufficient.
  claimEstablished,

  /// Council of Aetherion endorses the claimant.
  councilEndorsed,

  /// Sufficient recognition from other rulers or institutions obtained.
  recognized,

  /// Key regions controlled or recognized.
  keyRegionsSecured,

  /// Coronation validated by the engine; restoration complete.
  coronationValidated,

  /// Restoration complete and ruler restored.
  completed,
}

/// Conditions that must all hold before a coronation can be validated.
class RestorationConditions {
  const RestorationConditions({
    required this.minimumLegitimacy,
    required this.councilEndorsed,
    required this.recognitionsRequired,
    required this.keyRegionsRequired,
    required this.politicalObjectivesRequired,
  });

  /// Minimum legitimacy for restoration.
  final int minimumLegitimacy;

  /// Whether council endorsement is required.
  final bool councilEndorsed;

  /// Number of other players/qualifying institutions that must recognize.
  final int recognitionsRequired;

  /// Number of key regions that must be controlled or recognized.
  final int keyRegionsRequired;

  /// Number of major political objectives that must be completed.
  final int politicalObjectivesRequired;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RestorationConditions &&
        other.minimumLegitimacy == minimumLegitimacy &&
        other.councilEndorsed == councilEndorsed &&
        other.recognitionsRequired == recognitionsRequired &&
        other.keyRegionsRequired == keyRegionsRequired &&
        other.politicalObjectivesRequired == politicalObjectivesRequired;
  }

  @override
  int get hashCode => Object.hash(
    minimumLegitimacy,
    councilEndorsed,
    recognitionsRequired,
    keyRegionsRequired,
    politicalObjectivesRequired,
  );
}

/// The restoration attempt of a claimant to the Crown.
class Restoration {
  const Restoration({
    required this.claimantId,
    required this.stage,
    required this.conditions,
    required this.estatesEndorsing,
    required this.recognizers,
    required this.keyRegionsSecured,
    required this.objectivesCompleted,
    required this.beganTurn,
    this.completedTurn,
    this.restoredRulerId,
  });

  final String claimantId;
  final RestorationStage stage;
  final RestorationConditions conditions;

  /// Estate ids currently endorsing the claimant.
  final Set<String> estatesEndorsing;

  /// Player ids recognizing the claimant's restoration.
  final Set<String> recognizers;

  /// Key region ids controlled or recognized.
  final Set<String> keyRegionsSecured;

  /// Completed political objective ids.
  final Set<String> objectivesCompleted;

  final int beganTurn;
  final int? completedTurn;
  final String? restoredRulerId;

  /// Whether restoration has been completed and the Crown restored.
  bool get completed => stage == RestorationStage.completed;

  /// Whether every condition for coronation is satisfied.
  bool get conditionsMet =>
      recognizers.length >= conditions.recognitionsRequired &&
      keyRegionsSecured.length >= conditions.keyRegionsRequired &&
      objectivesCompleted.length >= conditions.politicalObjectivesRequired;

  Restoration copyWith({
    String? claimantId,
    RestorationStage? stage,
    RestorationConditions? conditions,
    Set<String>? estatesEndorsing,
    Set<String>? recognizers,
    Set<String>? keyRegionsSecured,
    Set<String>? objectivesCompleted,
    int? beganTurn,
    int? completedTurn,
    String? restoredRulerId,
  }) {
    return Restoration(
      claimantId: claimantId ?? this.claimantId,
      stage: stage ?? this.stage,
      conditions: conditions ?? this.conditions,
      estatesEndorsing: estatesEndorsing ?? this.estatesEndorsing,
      recognizers: recognizers ?? this.recognizers,
      keyRegionsSecured: keyRegionsSecured ?? this.keyRegionsSecured,
      objectivesCompleted: objectivesCompleted ?? this.objectivesCompleted,
      beganTurn: beganTurn ?? this.beganTurn,
      completedTurn: completedTurn ?? this.completedTurn,
      restoredRulerId: restoredRulerId ?? this.restoredRulerId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Restoration &&
        other.claimantId == claimantId &&
        other.stage == stage &&
        other.conditions == conditions &&
        setEquals(other.estatesEndorsing, estatesEndorsing) &&
        setEquals(other.recognizers, recognizers) &&
        setEquals(other.keyRegionsSecured, keyRegionsSecured) &&
        setEquals(other.objectivesCompleted, objectivesCompleted) &&
        other.beganTurn == beganTurn &&
        other.completedTurn == completedTurn &&
        other.restoredRulerId == restoredRulerId;
  }

  @override
  int get hashCode => Object.hash(
    claimantId,
    stage,
    conditions,
    estatesEndorsing,
    recognizers,
    keyRegionsSecured,
    objectivesCompleted,
    beganTurn,
    completedTurn,
    restoredRulerId,
  );

  @override
  String toString() =>
      'Restoration(${claimantId}, stage: $stage.name, completed: $completed)';
}

/// Key regions of Aetherion whose control or recognition matters to the Crown.
enum KeyRegionId { imperialHeartlands, northernBastion, scholarsValley }

/// Default restoration conditions: demanding but achievable through play.
const RestorationConditions defaultRestorationConditions =
    RestorationConditions(
      minimumLegitimacy: 75,
      councilEndorsed: true,
      recognitionsRequired: 1,
      keyRegionsRequired: 2,
      politicalObjectivesRequired: 2,
    );

/// The complete political state of the game, part of authoritative GameState.
class PoliticalState {
  const PoliticalState({
    required this.profiles,
    required this.council,
    required this.claims,
    required this.proposals,
    required this.events,
    this.restoration,
  });

  /// Per-player political profiles, keyed by player id.
  final Map<String, PoliticalProfile> profiles;

  /// The Council of Aetherion and its estates.
  final CouncilOfAetherion council;

  /// All claims to the Crown, active and resolved.
  final List<CrownClaim> claims;

  /// All political proposals, active and resolved.
  final List<PoliticalProposal> proposals;

  /// Political history, insertion order kept.
  final List<PoliticalEvent> events;

  /// Active restoration attempt, if any.
  final Restoration? restoration;

  /// Returns the profile for [playerId], or null when unknown.
  PoliticalProfile? profileOf(String playerId) => profiles[playerId];

  /// Returns the active claim for [playerId], if any.
  CrownClaim? activeClaimFor(String playerId) {
    for (final claim in claims) {
      if (claim.claimantId == playerId && claim.isActive) return claim;
    }
    return null;
  }

  /// Returns all active claims.
  List<CrownClaim> get activeClaims => claims.where((c) => c.isActive).toList();

  /// Returns pending political proposals.
  List<PoliticalProposal> get pendingProposals =>
      proposals.where((p) => p.isPending).toList();

  /// Whether a coronation has been validated and the Crown restored.
  bool get restorationCompleted =>
      restoration != null && restoration!.completed;

  /// The restored ruler id, if the Crown has been restored.
  String? get restoredRulerId => restoration?.restoredRulerId;

  PoliticalState copyWith({
    Map<String, PoliticalProfile>? profiles,
    CouncilOfAetherion? council,
    List<CrownClaim>? claims,
    List<PoliticalProposal>? proposals,
    List<PoliticalEvent>? events,
    Restoration? restoration,
  }) {
    return PoliticalState(
      profiles: profiles ?? this.profiles,
      council: council ?? this.council,
      claims: claims ?? this.claims,
      proposals: proposals ?? this.proposals,
      events: events ?? this.events,
      restoration: restoration ?? this.restoration,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalState &&
        other.profiles.length == profiles.length &&
        other.profiles.entries.every((e) => profiles[e.key] == e.value) &&
        other.council == council &&
        listEqualsAny(other.claims, claims) &&
        listEqualsAny(other.proposals, proposals) &&
        listEqualsAny(other.events, events) &&
        other.restoration == restoration;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(
      profiles.entries
          .map((entry) => Object.hash(entry.key, entry.value))
          .toList()
        ..sort(),
    ),
    council,
    Object.hashAll(claims),
    Object.hashAll(proposals),
    Object.hashAll(events),
    restoration,
  );

  @override
  String toString() =>
      'PoliticalState(players: ${profiles.length}, claims: ${claims.length}, '
      'proposals: ${proposals.length}, restoration: $restoration)';
}

/// Builds the deterministic initial political state for [players].
PoliticalState politicalStateInitial(List<PlayerState> players) {
  final profiles = <String, PoliticalProfile>{};
  for (final player in players) {
    profiles[player.id] = PoliticalProfile(
      playerId: player.id,
      legitimacy: Legitimacy(startingLegitimacy),
    );
  }

  final council = CouncilOfAetherion.initial();

  return PoliticalState(
    profiles: Map.unmodifiable(profiles),
    council: council,
    claims: const [],
    proposals: const [],
    events: const [],
    restoration: null,
  );
}

/// The Council of Aetherion with its five estates.
class CouncilOfAetherion {
  const CouncilOfAetherion({required this.estates});

  final List<CouncilEstate> estates;

  /// Creates the initial council: five estates, neutral satisfaction,
  /// equal influence weights, no support for any claimant.
  factory CouncilOfAetherion.initial() {
    final estates = <CouncilEstate>[];
    for (final estateId in EstateId.valuesInOrder) {
      estates.add(
        CouncilEstate(
          id: estateId,
          name: estateDisplayName(estateId),
          influence: estateInfluence(estateId),
          satisfaction: 50,
        ),
      );
    }
    return CouncilOfAetherion(estates: List.unmodifiable(estates));
  }

  CouncilEstate estate(EstateId id) {
    for (final estate in estates) {
      if (estate.id == id) return estate;
    }
    throw ArgumentError('Unknown council estate ${id.name}.');
  }

  /// Computes the council's political support for [claimantId].
  PoliticalSupport supportFor(String claimantId, int currentRound) {
    final estateSupport = <EstateId, int>{};
    var weightedTotal = 0;
    var weightTotal = 0;
    for (final estate in estates) {
      final support = estate.supportFor(claimantId);
      estateSupport[estate.id] = support;
      weightedTotal += support * estate.influence;
      weightTotal += estate.influence;
    }
    final weightedSupport = weightTotal == 0
        ? 0
        : (weightedTotal / weightTotal).round().clamp(0, 100);
    final endorsed = weightedSupport >= councilEndorsementThreshold;
    return PoliticalSupport(
      claimantId: claimantId,
      estateSupport: Map.unmodifiable(estateSupport),
      weightedSupport: weightedSupport,
      endorsed: endorsed,
    );
  }

  CouncilOfAetherion copyWith({List<CouncilEstate>? estates}) {
    return CouncilOfAetherion(estates: estates ?? this.estates);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CouncilOfAetherion &&
        listEqualsCouncil(other.estates, estates);
  }

  @override
  int get hashCode => Object.hashAll(estates);

  @override
  String toString() => 'CouncilOfAetherion(estates: ${estates.length})';
}

String estateDisplayName(EstateId id) {
  switch (id) {
    case EstateId.nobility:
      return 'The Nobility';
    case EstateId.merchantHouses:
      return 'The Merchant Houses';
    case EstateId.clergy:
      return 'The Clergy';
    case EstateId.militaryCommand:
      return 'The Military Command';
    case EstateId.regionalGovernors:
      return 'The Regional Governors';
  }
}

int estateInfluence(EstateId id) {
  switch (id) {
    case EstateId.nobility:
      return 25;
    case EstateId.merchantHouses:
      return 20;
    case EstateId.clergy:
      return 20;
    case EstateId.militaryCommand:
      return 20;
    case EstateId.regionalGovernors:
      return 15;
  }
}

bool listEqualsCouncil(List<CouncilEstate> a, List<CouncilEstate> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
