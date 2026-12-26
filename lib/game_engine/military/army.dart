import 'army_composition.dart';

/// An immutable army: a named stack of soldiers belonging to one player.
class Army {
  const Army({
    required this.id,
    required this.playerId,
    required this.name,
    required this.composition,
    required this.homeRegionId,
    required this.createdTurn,
  });

  final String id;
  final String playerId;
  final String name;
  final ArmyComposition composition;
  final String homeRegionId;
  final int createdTurn;

  int get totalUnits => composition.totalUnits;
  bool get isEmpty => composition.isEmpty;
  int get attackStrength => composition.attackStrength;
  int get defenseStrength => composition.defenseStrength;
  int get movement => composition.movement;

  Army copyWith({
    String? name,
    ArmyComposition? composition,
    String? homeRegionId,
    int? createdTurn,
  }) => Army(
    id: id,
    playerId: playerId,
    name: name ?? this.name,
    composition: composition ?? this.composition,
    homeRegionId: homeRegionId ?? this.homeRegionId,
    createdTurn: createdTurn ?? this.createdTurn,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Army &&
        other.id == id &&
        other.playerId == playerId &&
        other.name == name &&
        other.composition == composition &&
        other.homeRegionId == homeRegionId &&
        other.createdTurn == createdTurn;
  }

  @override
  int get hashCode =>
      Object.hash(id, playerId, name, composition, homeRegionId, createdTurn);

  @override
  String toString() =>
      'Army($id, ${composition.totalUnits} soldiers, $homeRegionId)';
}
