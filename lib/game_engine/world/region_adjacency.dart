import 'region.dart';

/// Fixed land adjacency between the eight regions of Aetherion.
///
/// The map is symmetric, has no self-links, includes every [RegionId], and is
/// fully connected. It records geography only; movement and conquest rules
/// are not implemented in this milestone.
class RegionAdjacency {
  const RegionAdjacency._();

  /// Adjacent regions for every region in the world.
  static const Map<RegionId, List<RegionId>> neighbors = {
    RegionId.imperialHeartlands: [
      RegionId.verdantPlains,
      RegionId.ironMountains,
      RegionId.oldwood,
      RegionId.southernMarches,
    ],
    RegionId.verdantPlains: [
      RegionId.imperialHeartlands,
      RegionId.ironMountains,
      RegionId.southernMarches,
      RegionId.easternCoast,
    ],
    RegionId.ironMountains: [
      RegionId.imperialHeartlands,
      RegionId.verdantPlains,
      RegionId.northernBastion,
      RegionId.scholarsValley,
    ],
    RegionId.easternCoast: [
      RegionId.verdantPlains,
      RegionId.oldwood,
      RegionId.southernMarches,
    ],
    RegionId.oldwood: [
      RegionId.imperialHeartlands,
      RegionId.easternCoast,
      RegionId.northernBastion,
      RegionId.scholarsValley,
    ],
    RegionId.southernMarches: [
      RegionId.imperialHeartlands,
      RegionId.verdantPlains,
      RegionId.easternCoast,
    ],
    RegionId.northernBastion: [
      RegionId.ironMountains,
      RegionId.oldwood,
      RegionId.scholarsValley,
    ],
    RegionId.scholarsValley: [
      RegionId.ironMountains,
      RegionId.oldwood,
      RegionId.northernBastion,
    ],
  };

  /// Returns the regions adjacent to [regionId], in canonical order.
  static List<RegionId> neighborsOf(RegionId regionId) =>
      List.unmodifiable(neighbors[regionId]!);

  /// Whether [a] and [b] share a land border. A region is not adjacent to
  /// itself.
  static bool areAdjacent(RegionId a, RegionId b) =>
      a != b && neighbors[a]!.contains(b);

  /// Whether the adjacency graph reaches every region from any starting
  /// region.
  static bool get isConnected {
    final visited = <RegionId>{};
    final pending = <RegionId>[RegionId.values.first];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!visited.add(current)) continue;
      pending.addAll(neighbors[current]!);
    }
    return visited.length == RegionId.values.length;
  }
}
