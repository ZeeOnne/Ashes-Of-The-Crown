import 'council_of_aetherion.dart';

/// Basis on which a claim to the Crown may be founded.
enum ClaimType {
  dynastic,
  politicalRecognition,
  regionalSupport,
  councilEndorsement,
  majorAchievement,
}

/// Progression stage of a claim.
enum ClaimStage {
  /// Claim has been formally established.
  established,

  /// Claim has been strengthened through political effort.
  strengthened,

  /// Claim is endorsed by the Council of Aetherion.
  endorsed,

  /// Claim is actively contested by a rival.
  contested,

  /// Claim was withdrawn by its claimant.
  withdrawn,

  /// Claim was resolved by a negotiated settlement.
  settled,
}

/// Requirements a claim must satisfy before it can progress to the next stage.
class ClaimRequirements {
  const ClaimRequirements({
    required this.minimumLegitimacy,
    required this.requiredEstates,
    required this.requiredRecognitions,
    required this.requiredKeyRegions,
    required this.minimumStrength,
  });

  /// Minimum legitimacy the claimant must hold.
  final int minimumLegitimacy;

  /// Number of distinct council estates that must support the claim.
  final int requiredEstates;

  /// Number of other players who must recognize the claim.
  final int requiredRecognitions;

  /// Number of key regions that must be controlled or recognized.
  final int requiredKeyRegions;

  /// Minimum claim strength (0..100).
  final int minimumStrength;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ClaimRequirements &&
        other.minimumLegitimacy == minimumLegitimacy &&
        other.requiredEstates == requiredEstates &&
        other.requiredRecognitions == requiredRecognitions &&
        other.requiredKeyRegions == requiredKeyRegions &&
        other.minimumStrength == minimumStrength;
  }

  @override
  int get hashCode => Object.hash(
    minimumLegitimacy,
    requiredEstates,
    requiredRecognitions,
    requiredKeyRegions,
    minimumStrength,
  );
}

/// A player's claim to the Crown of Aetherion.
///
/// A player may hold at most one active claim at a time, which prevents
/// unlimited claim creation and repeated free legitimacy gains.
class CrownClaim {
  const CrownClaim({
    required this.id,
    required this.claimantId,
    required this.claimType,
    required this.stage,
    required this.requirements,
    required this.strength,
    this.requirementsMet = const {},
    this.supporters = const {},
    this.challengers = const {},
    required this.establishedTurn,
    this.lastStrengthenedTurn,
    this.lastContestedTurn,
    this.settledBy,
    this.withdrawnTurn,
  });

  final String id;
  final String claimantId;
  final ClaimType claimType;
  final ClaimStage stage;
  final ClaimRequirements requirements;

  /// Current claim strength (0..100), bounded.
  final int strength;

  /// Requirement keys already satisfied.
  final Set<String> requirementsMet;

  /// Player ids supporting this claim.
  final Set<String> supporters;

  /// Player ids challenging this claim.
  final Set<String> challengers;

  final int establishedTurn;
  final int? lastStrengthenedTurn;
  final int? lastContestedTurn;
  final String? settledBy;
  final int? withdrawnTurn;

  /// Whether the claim is currently active (not withdrawn or settled).
  bool get isActive =>
      stage != ClaimStage.withdrawn && stage != ClaimStage.settled;

  /// Whether all requirements for the current stage are satisfied.
  bool get requirementsComplete =>
      requirementsMet.length >=
      requirements.requiredEstates +
          requirements.requiredRecognitions +
          requirements.requiredKeyRegions;

  /// The primary claimant's display-facing claim strength.
  int get effectiveStrength => strength.clamp(0, 100);

  CrownClaim copyWith({
    String? id,
    String? claimantId,
    ClaimType? claimType,
    ClaimStage? stage,
    ClaimRequirements? requirements,
    int? strength,
    Set<String>? requirementsMet,
    Set<String>? supporters,
    Set<String>? challengers,
    int? establishedTurn,
    int? lastStrengthenedTurn,
    int? lastContestedTurn,
    String? settledBy,
    int? withdrawnTurn,
  }) {
    return CrownClaim(
      id: id ?? this.id,
      claimantId: claimantId ?? this.claimantId,
      claimType: claimType ?? this.claimType,
      stage: stage ?? this.stage,
      requirements: requirements ?? this.requirements,
      strength: strength ?? this.strength,
      requirementsMet: requirementsMet ?? this.requirementsMet,
      supporters: supporters ?? this.supporters,
      challengers: challengers ?? this.challengers,
      establishedTurn: establishedTurn ?? this.establishedTurn,
      lastStrengthenedTurn: lastStrengthenedTurn ?? this.lastStrengthenedTurn,
      lastContestedTurn: lastContestedTurn ?? this.lastContestedTurn,
      settledBy: settledBy ?? this.settledBy,
      withdrawnTurn: withdrawnTurn ?? this.withdrawnTurn,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CrownClaim &&
        other.id == id &&
        other.claimantId == claimantId &&
        other.claimType == claimType &&
        other.stage == stage &&
        other.requirements == requirements &&
        other.strength == strength &&
        setEquals(other.requirementsMet, requirementsMet) &&
        setEquals(other.supporters, supporters) &&
        setEquals(other.challengers, challengers) &&
        other.establishedTurn == establishedTurn &&
        other.lastStrengthenedTurn == lastStrengthenedTurn &&
        other.lastContestedTurn == lastContestedTurn &&
        other.settledBy == settledBy &&
        other.withdrawnTurn == withdrawnTurn;
  }

  @override
  int get hashCode => Object.hash(
    id,
    claimantId,
    claimType,
    stage,
    requirements,
    strength,
    requirementsMet,
    supporters,
    challengers,
    establishedTurn,
    lastStrengthenedTurn,
    lastContestedTurn,
    settledBy,
    withdrawnTurn,
  );

  @override
  String toString() =>
      'CrownClaim($id, ${claimantId}, $stage, strength: $strength)';
}
