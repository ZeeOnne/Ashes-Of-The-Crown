import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RegionAdjacency', () {
    test('defines adjacency for all eight existing regions', () {
      expect(RegionId.values, hasLength(8));
      expect(RegionAdjacency.neighbors.keys.toSet(), RegionId.values.toSet());
      expect(RegionAdjacency.neighbors, hasLength(8));

      for (final region in RegionId.values) {
        final neighbors = RegionAdjacency.neighborsOf(region);
        expect(neighbors, isNotEmpty);
        expect(neighbors, isNot(contains(region)));
        expect(neighbors.toSet(), hasLength(neighbors.length));
        for (final neighbor in neighbors) {
          expect(RegionId.values, contains(neighbor));
        }
      }
    });

    test('adjacency is symmetric and exposes lookup helpers', () {
      final world = WorldGenerator.generate(42);
      for (final region in RegionId.values) {
        for (final neighbor in RegionAdjacency.neighborsOf(region)) {
          expect(
            RegionAdjacency.areAdjacent(region, neighbor),
            isTrue,
            reason: '${region.name} should be adjacent to ${neighbor.name}',
          );
          expect(
            RegionAdjacency.areAdjacent(neighbor, region),
            isTrue,
            reason: '${neighbor.name} should be adjacent to ${region.name}',
          );
          expect(RegionAdjacency.neighborsOf(neighbor), contains(region));
          expect(world.areAdjacent(region, neighbor), isTrue);
          expect(world.neighborsOf(region), contains(neighbor));
        }
        expect(RegionAdjacency.areAdjacent(region, region), isFalse);
        expect(world.areAdjacent(region, region), isFalse);
      }
      expect(
        RegionAdjacency.areAdjacent(
          RegionId.verdantPlains,
          RegionId.northernBastion,
        ),
        isFalse,
      );
    });

    test('the regional map is one connected component', () {
      expect(RegionAdjacency.isConnected, isTrue);

      final visited = <RegionId>{};
      final frontier = <RegionId>[RegionId.scholarsValley];
      while (frontier.isNotEmpty) {
        final current = frontier.removeLast();
        if (!visited.add(current)) continue;
        frontier.addAll(RegionAdjacency.neighborsOf(current));
      }
      expect(visited, RegionId.values.toSet());
      expect(visited, hasLength(8));
    });

    test('neighbor lists cannot be mutated by callers', () {
      final neighbors = RegionAdjacency.neighborsOf(RegionId.oldwood);
      expect(
        () => neighbors.add(RegionId.ironMountains),
        throwsUnsupportedError,
      );
    });
  });
}
