import '../factions/faction.dart';
import '../factions/faction_catalog.dart';
import '../resources/resource_inventory.dart';
import 'player_profile.dart';

/// A player's state at the start of a game.
class PlayerState {
  const PlayerState({required this.profile, required this.resources});

  final PlayerProfile profile;

  /// Complete resource inventory, including Crowns (the treasury).
  final ResourceInventory resources;

  String get id => profile.id;
  String get displayName => profile.displayName;
  FactionId get factionId => profile.factionId;

  /// The player's faction definition from the catalog.
  FactionDefinition get faction => FactionCatalog.byId(profile.factionId);

  /// Current treasury in Crowns.
  int get treasury => resources.crown;

  /// Returns a copy with a replaced resource inventory.
  PlayerState copyWith({ResourceInventory? resources}) =>
      PlayerState(profile: profile, resources: resources ?? this.resources);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayerState &&
        other.profile == profile &&
        other.resources == resources;
  }

  @override
  int get hashCode => Object.hash(profile, resources);

  @override
  String toString() => 'PlayerState(${profile.id}, ${profile.factionId.name})';
}
