import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SeedGenerator', () {
    test('is deterministic for the same entropy', () {
      expect(
        SeedGenerator.generate(entropy: 12345),
        SeedGenerator.generate(entropy: 12345),
      );
      expect(
        SeedGenerator.generate(entropy: 0),
        SeedGenerator.generate(entropy: 0),
      );
      expect(
        SeedGenerator.generate(entropy: -987654321),
        SeedGenerator.generate(entropy: -987654321),
      );
    });

    test('produces positive 32-bit seeds', () {
      for (var entropy = 0; entropy < 200; entropy++) {
        final seed = SeedGenerator.generate(entropy: entropy * 7919);
        expect(seed, greaterThan(0));
        expect(seed, lessThanOrEqualTo(SeedGenerator.maxAcceptedSeed));
        expect(SeedGenerator.isAccepted(seed), isTrue);
      }
    });

    test('different entropy values produce varied seeds', () {
      final seeds = {
        for (var entropy = 0; entropy < 50; entropy++)
          SeedGenerator.generate(entropy: entropy),
      };
      expect(seeds.length, greaterThan(40));
    });

    test('generated seeds initialize playable games', () {
      final seed = SeedGenerator.generate(entropy: 77);
      final state = GameInitializer.initialize(
        GameConfiguration(
          seed: seed,
          difficulty: GameDifficulty.medium,
          players: const [
            PlayerProfile(
              id: 'p1',
              displayName: 'Alice',
              factionId: FactionId.houseValtherion,
            ),
            PlayerProfile(
              id: 'p2',
              displayName: 'Bob',
              factionId: FactionId.houseDravenhold,
            ),
          ],
        ),
      );
      expect(state.seed, seed);
      expect(state.world.seed, seed);
    });

    test('accepted seed range covers 32-bit values', () {
      expect(SeedGenerator.isAccepted(SeedGenerator.minAcceptedSeed), isTrue);
      expect(SeedGenerator.isAccepted(SeedGenerator.maxAcceptedSeed), isTrue);
      expect(
        SeedGenerator.isAccepted(SeedGenerator.minAcceptedSeed - 1),
        isFalse,
      );
      expect(
        SeedGenerator.isAccepted(SeedGenerator.maxAcceptedSeed + 1),
        isFalse,
      );
    });
  });
}
