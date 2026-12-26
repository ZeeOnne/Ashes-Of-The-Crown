import '../internal/equality.dart';
import 'region.dart';
import 'region_adjacency.dart';

/// The generated world of Aetherion for a single game.
///
/// A [World] contains exactly one [Region] for every [RegionId], generated
/// deterministically from [seed]. It does not contain ownership; ownership is
/// assigned when the game is initialized (see `GameState`).
class World {
  World({required this.seed, required List<Region> regions})
    : regions = List.unmodifiable(regions) {
    if (this.regions.length != RegionId.values.length) {
      throw ArgumentError.value(
        this.regions.length,
        'regions',
        'Aetherion must contain exactly ${RegionId.values.length} regions.',
      );
    }
    final seen = <RegionId>{};
    for (final region in this.regions) {
      if (!seen.add(region.id)) {
        throw ArgumentError('Duplicate region ${region.id.name}.');
      }
    }
    for (final id in RegionId.values) {
      if (!seen.contains(id)) {
        throw ArgumentError('Missing region ${id.name}.');
      }
    }
  }

  /// Name of the continent.
  static const String continentName = 'Aetherion';

  /// Seed used to generate this world. The raw seed is preserved, including
  /// zero and negative values.
  final int seed;

  /// All eight regions in canonical [RegionId] order.
  final List<Region> regions;

  /// Looks up a region by its identifier.
  Region regionById(RegionId id) {
    for (final region in regions) {
      if (region.id == id) return region;
    }
    throw ArgumentError.value(id, 'id', 'Unknown region.');
  }

  /// Returns the regions adjacent to [id], in canonical order.
  List<RegionId> neighborsOf(RegionId id) => RegionAdjacency.neighborsOf(id);

  /// Whether [a] and [b] share a land border.
  bool areAdjacent(RegionId a, RegionId b) => RegionAdjacency.areAdjacent(a, b);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is World &&
        other.seed == seed &&
        listEquals(other.regions, regions);
  }

  @override
  int get hashCode => Object.hash(seed, Object.hashAll(regions));
}
