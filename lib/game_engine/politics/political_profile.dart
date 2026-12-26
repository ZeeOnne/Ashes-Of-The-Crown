/// A player's standing in the politics of the fallen kingdom.
///
/// [legitimacy] is the recognized right to rule. Influence as a spendable
/// currency is the existing `ResourceType.influence` resource; this profile
/// tracks political *standing*, not a second currency.
import 'council_of_aetherion.dart';
import 'legitimacy.dart';

class PoliticalProfile {
  const PoliticalProfile({
    required this.playerId,
    required this.legitimacy,
    this.recognizedBy = const {},
    this.treatiesHonored = 0,
    this.treatiesBroken = 0,
    this.scandals = 0,
    this.commitmentsMade = const {},
    this.commitmentsFulfilled = const {},
    this.commitmentsFailed = const {},
  });

  final String playerId;
  final Legitimacy legitimacy;

  /// Player ids that have granted this ruler diplomatic recognition.
  final Set<String> recognizedBy;

  /// Treaties this ruler has seen through to completion.
  final int treatiesHonored;

  /// Treaties this ruler has voluntarily broken.
  final int treatiesBroken;

  /// Political scandals attributed to this ruler.
  final int scandals;

  /// Commitment ids this ruler has entered into.
  final Set<String> commitmentsMade;

  /// Commitment ids this ruler has fulfilled.
  final Set<String> commitmentsFulfilled;

  /// Commitment ids this ruler has failed to honor.
  final Set<String> commitmentsFailed;

  /// Whether this ruler has any active claim to the Crown.
  bool get hasActiveClaim => false;

  int get netTreatyRecord => treatiesHonored - treatiesBroken;

  PoliticalProfile copyWith({
    String? playerId,
    Legitimacy? legitimacy,
    Set<String>? recognizedBy,
    int? treatiesHonored,
    int? treatiesBroken,
    int? scandals,
    Set<String>? commitmentsMade,
    Set<String>? commitmentsFulfilled,
    Set<String>? commitmentsFailed,
  }) {
    return PoliticalProfile(
      playerId: playerId ?? this.playerId,
      legitimacy: legitimacy ?? this.legitimacy,
      recognizedBy: recognizedBy ?? this.recognizedBy,
      treatiesHonored: treatiesHonored ?? this.treatiesHonored,
      treatiesBroken: treatiesBroken ?? this.treatiesBroken,
      scandals: scandals ?? this.scandals,
      commitmentsMade: commitmentsMade ?? this.commitmentsMade,
      commitmentsFulfilled: commitmentsFulfilled ?? this.commitmentsFulfilled,
      commitmentsFailed: commitmentsFailed ?? this.commitmentsFailed,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalProfile &&
        other.playerId == playerId &&
        other.legitimacy == legitimacy &&
        setEquals(other.recognizedBy, recognizedBy) &&
        other.treatiesHonored == treatiesHonored &&
        other.treatiesBroken == treatiesBroken &&
        other.scandals == scandals &&
        setEquals(other.commitmentsMade, commitmentsMade) &&
        setEquals(other.commitmentsFulfilled, commitmentsFulfilled) &&
        setEquals(other.commitmentsFailed, commitmentsFailed);
  }

  @override
  int get hashCode => Object.hash(
      playerId,
      legitimacy,
      recognizedBy,
      treatiesHonored,
      treatiesBroken,
      scandals,
      commitmentsMade,
      commitmentsFulfilled,
      commitmentsFailed);

  @override
  String toString() =>
      'PoliticalProfile($playerId, legitimacy: ${legitimacy.value})';
}

/// A player's derived political influence — their capacity to sway the council
/// and other rulers.
///
/// This is a read-only assessment, not a currency. It is computed from
/// legitimacy, estate support, and controlled key regions, and is intentionally
/// not simply proportional to military strength or total territory count.
class PoliticalInfluence {
  const PoliticalInfluence({
    required this.playerId,
    required this.fromLegitimacy,
    required this.fromEstates,
    required this.fromKeyRegions,
    required this.fromRecognition,
  });

  final String playerId;

  /// Influence derived from legitimacy (0..25).
  final int fromLegitimacy;

  /// Influence derived from council estate support (0..35).
  final int fromEstates;

  /// Influence derived from control of key regions (0..25).
  final int fromKeyRegions;

  /// Influence derived from diplomatic recognition by other rulers (0..15).
  final int fromRecognition;

  /// Total political influence (0..100).
  int get total =>
      (fromLegitimacy + fromEstates + fromKeyRegions + fromRecognition)
          .clamp(0, 100);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PoliticalInfluence &&
        other.playerId == playerId &&
        other.fromLegitimacy == fromLegitimacy &&
        other.fromEstates == fromEstates &&
        other.fromKeyRegions == fromKeyRegions &&
        other.fromRecognition == fromRecognition;
  }

  @override
  int get hashCode =>
      Object.hash(playerId, fromLegitimacy, fromEstates, fromKeyRegions,
          fromRecognition);

  @override
  String toString() =>
      'PoliticalInfluence($playerId, total: $total)';
}

/// Maximum regions that count toward key-region influence (prevents territory
/// sprawl from dominating influence).
const int maxKeyRegionsForInfluence = 3;
