import '../internal/equality.dart';
import 'army.dart';
import 'army_location.dart';
import 'siege.dart';
import 'war.dart';

class MilitaryLogEntry {
  const MilitaryLogEntry({
    required this.turn,
    required this.type,
    required this.description,
  });

  final int turn;
  final String type;
  final String description;
}

/// The complete military layer of a game: armies, their locations, wars and
/// sieges.
///
/// All collections are immutable and canonically ordered. The authoritative
/// [GameState] carries one of these, so recruitment, movement, combat, war
/// and siege outcomes persist in the state that the host broadcasts.
class MilitaryState {
  const MilitaryState({
    this.armies = const <Army>[],
    this.locations = const <ArmyLocation>[],
    this.wars = const <War>[],
    this.sieges = const <Siege>[],
    this.log = const <MilitaryLogEntry>[],
    this.nextArmyId = 1,
    this.nextWarId = 1,
    this.nextSiegeId = 1,
    this.nextUnitId = 1,
    this.recruitmentThisRound = const <String, int>{},
  });

  factory MilitaryState.empty() => const MilitaryState();

  final List<Army> armies;
  final List<ArmyLocation> locations;
  final List<War> wars;
  final List<Siege> sieges;
  final List<MilitaryLogEntry> log;
  final int nextArmyId;
  final int nextWarId;
  final int nextSiegeId;
  final int nextUnitId;
  final Map<String, int> recruitmentThisRound;

  Army? armyById(String id) {
    for (final army in armies) {
      if (army.id == id) return army;
    }
    return null;
  }

  ArmyLocation? locationOf(String armyId) {
    for (final location in locations) {
      if (location.armyId == armyId) return location;
    }
    return null;
  }

  List<Army> armiesOfPlayer(String playerId) =>
      armies.where((army) => army.playerId == playerId).toList();

  War? warById(String id) {
    for (final war in wars) {
      if (war.id == id) return war;
    }
    return null;
  }

  List<War> warsBetween(String a, String b) => wars.where((war) {
    return (war.attackerId == a && war.defenderId == b) ||
        (war.attackerId == b && war.defenderId == a);
  }).toList();

  War? activeWarBetween(String a, String b) {
    for (final war in warsBetween(a, b)) {
      if (war.isActive) return war;
    }
    return null;
  }

  Siege? siegeAt(String settlementId) {
    for (final siege in sieges) {
      if (siege.settlementId == settlementId && siege.isActive) return siege;
    }
    return null;
  }

  MilitaryState copyWith({
    List<Army>? armies,
    List<ArmyLocation>? locations,
    List<War>? wars,
    List<Siege>? sieges,
    List<MilitaryLogEntry>? log,
    int? nextArmyId,
    int? nextWarId,
    int? nextSiegeId,
    int? nextUnitId,
    Map<String, int>? recruitmentThisRound,
  }) => MilitaryState(
    armies: armies ?? this.armies,
    locations: locations ?? this.locations,
    wars: wars ?? this.wars,
    sieges: sieges ?? this.sieges,
    log: log ?? this.log,
    nextArmyId: nextArmyId ?? this.nextArmyId,
    nextWarId: nextWarId ?? this.nextWarId,
    nextSiegeId: nextSiegeId ?? this.nextSiegeId,
    nextUnitId: nextUnitId ?? this.nextUnitId,
    recruitmentThisRound: recruitmentThisRound ?? this.recruitmentThisRound,
  );

  MilitaryState addLog(int turn, String type, String description) => copyWith(
    log: [
      ...log,
      MilitaryLogEntry(turn: turn, type: type, description: description),
    ],
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MilitaryState &&
        listEquals(other.armies, armies) &&
        listEquals(other.locations, locations) &&
        listEquals(other.wars, wars) &&
        listEquals(other.sieges, sieges) &&
        listEquals(other.log, log) &&
        other.nextArmyId == nextArmyId &&
        other.nextWarId == nextWarId &&
        other.nextSiegeId == nextSiegeId;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(armies),
    Object.hashAll(locations),
    Object.hashAll(wars),
    Object.hashAll(sieges),
    Object.hashAll(log),
    nextArmyId,
    nextWarId,
    nextSiegeId,
    nextUnitId,
    Object.hashAll(recruitmentThisRound.entries),
  );

  @override
  String toString() =>
      'MilitaryState(armies: ${armies.length}, wars: ${wars.length}, '
      'sieges: ${sieges.length})';
}
