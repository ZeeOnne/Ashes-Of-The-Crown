import '../factions/faction.dart';

/// Who makes decisions for a player.
///
/// Milestone 4 supports local human players only. The engine already records a
/// controller per profile so a future AI driver can be added without changing
/// configuration, state, or command plumbing; [PlayerController.ai] is
/// reserved and rejected by `GameSetupValidator` until AI exists.
enum PlayerController { human, ai }

/// A player's identity and chosen faction before the game starts.
///
/// [id] is a stable, unique identifier (useful for saves and future
/// player-hosted sessions); [displayName] is shown in the UI. Both must be
/// non-empty after trimming, and no two players may select the same faction.
class PlayerProfile {
  const PlayerProfile({
    required this.id,
    required this.displayName,
    required this.factionId,
    this.controller = PlayerController.human,
  });

  final String id;
  final String displayName;
  final FactionId factionId;

  /// Who controls this player. Only [PlayerController.human] is supported.
  final PlayerController controller;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayerProfile &&
        other.id == id &&
        other.displayName == displayName &&
        other.factionId == factionId &&
        other.controller == controller;
  }

  @override
  int get hashCode => Object.hash(id, displayName, factionId, controller);

  @override
  String toString() => 'PlayerProfile($id, $displayName, ${factionId.name})';
}
