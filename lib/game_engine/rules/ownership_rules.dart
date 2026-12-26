import '../game/game_state.dart';
import '../world/region.dart';

/// Reasons a region ownership change can be rejected.
enum OwnershipError { unknownRegion, unknownPlayer, settlementsPresent }

/// Thrown when a region ownership change is invalid.
class OwnershipException implements Exception {
  const OwnershipException(this.error, this.message);

  final OwnershipError error;
  final String message;

  @override
  String toString() => 'OwnershipException(${error.name}): $message';
}

/// Validated ownership changes for regions of Aetherion.
///
/// This milestone deliberately provides no conquest or military movement.
/// Ownership changes are explicit immutable state transitions that exist so
/// future rules (diplomacy, scenarios, conquest) can reuse the validation.
class OwnershipRules {
  const OwnershipRules._();

  /// Changes the owner of [regionId] to [newOwnerId], or unclaims it when
  /// [newOwnerId] is `null`.
  ///
  /// Rules:
  /// - the region must exist in the world;
  /// - [newOwnerId], when non-null, must identify an existing player;
  /// - a region containing settlements cannot be unclaimed;
  /// - reassigning an owned region to another player transfers its territory
  ///   and settlements together; assigning the same owner is a no-op.
  static GameState changeRegionOwner(
    GameState state, {
    required RegionId regionId,
    required String? newOwnerId,
  }) {
    if (!RegionId.values.contains(regionId)) {
      throw OwnershipException(
        OwnershipError.unknownRegion,
        'Region "${regionId.name}" does not exist.',
      );
    }
    final territory = state.territoryOf(regionId);

    if (newOwnerId != null && state.playerById(newOwnerId) == null) {
      throw OwnershipException(
        OwnershipError.unknownPlayer,
        'Player "$newOwnerId" does not exist.',
      );
    }
    if (newOwnerId == null && territory.settlements.isNotEmpty) {
      throw OwnershipException(
        OwnershipError.settlementsPresent,
        'Region ${regionId.displayName} contains settlements and cannot be '
        'unclaimed.',
      );
    }
    if (territory.ownerId == newOwnerId) return state;

    final updated = territory.withOwner(newOwnerId);
    return state.copyWith(
      territories: [
        for (final current in state.territories)
          if (current.regionId == regionId) updated else current,
      ],
    );
  }
}
