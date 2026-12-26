import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_test_helpers.dart';

Matcher throwsOwnershipError(OwnershipError error) {
  return throwsA(
    isA<OwnershipException>().having((e) => e.error, 'error', error),
  );
}

void main() {
  group('OwnershipRules.changeRegionOwner', () {
    test('transfers a populated region and its settlements together', () {
      final original = initialize();
      final region = original.regionsOwnedBy('p0').single.id;
      final settlementId = original.settlementsOwnedBy('p0').single.id;

      final updated = OwnershipRules.changeRegionOwner(
        original,
        regionId: region,
        newOwnerId: 'p1',
      );

      expect(updated.ownerIdOf(region), 'p1');
      expect(updated.ownerOf(region)?.id, 'p1');
      expect(updated.regionsOwnedBy('p0'), isEmpty);
      expect(
        updated.regionsOwnedBy('p1').map((item) => item.id),
        contains(region),
      );
      expect(updated.settlementsOwnedBy('p0'), isEmpty);
      expect(updated.settlementById(settlementId), isNotNull);
      expect(
        updated.settlementsOwnedBy('p1').map((settlement) => settlement.id),
        contains(settlementId),
      );

      final p0Domain = updated.domainOf('p0');
      final p1Domain = updated.domainOf('p1');
      expect(p0Domain.statistics.regionCount, 0);
      expect(p0Domain.statistics.settlementCount, 0);
      expect(p0Domain.statistics.buildingCount, 0);
      expect(p0Domain.statistics.assetValue, 0);
      expect(p0Domain.resources, StartingEconomy.standard);
      expect(p1Domain.statistics.regionCount, 2);
      expect(p1Domain.statistics.settlementCount, 2);
      expect(p1Domain.statistics.buildingCount, 2);
      expect(p1Domain.statistics.assetValue, 80);
      expect(p1Domain.statistics.totalEconomicValue, 640);

      // Validated ownership changes do not alter the original state.
      expect(original.ownerIdOf(region), 'p0');
      expect(original.settlementsOwnedBy('p0'), hasLength(1));
      expect(updated, isNot(original));

      final repeated = OwnershipRules.changeRegionOwner(
        original,
        regionId: region,
        newOwnerId: 'p1',
      );
      expect(repeated, updated);
    });

    test('assigning the same owner is a no-op', () {
      final state = initialize();
      final region = state.regionsOwnedBy('p0').single.id;
      final same = OwnershipRules.changeRegionOwner(
        state,
        regionId: region,
        newOwnerId: 'p0',
      );
      expect(same, state);
      expect(same.hashCode, state.hashCode);

      final unclaimed = state.unclaimedRegions.first.id;
      final stillUnclaimed = OwnershipRules.changeRegionOwner(
        state,
        regionId: unclaimed,
        newOwnerId: null,
      );
      expect(stillUnclaimed, state);
    });

    test('can claim an empty region and unclaim it again', () {
      final original = initialize();
      final region = original.unclaimedRegions.first.id;

      final claimed = OwnershipRules.changeRegionOwner(
        original,
        regionId: region,
        newOwnerId: 'p0',
      );
      expect(claimed.ownerIdOf(region), 'p0');
      expect(claimed.regionsOwnedBy('p0'), hasLength(2));
      expect(claimed.settlementsOwnedBy('p0'), hasLength(1));
      expect(
        claimed.unclaimedRegions,
        hasLength(original.unclaimedRegions.length - 1),
      );

      final unclaimed = OwnershipRules.changeRegionOwner(
        claimed,
        regionId: region,
        newOwnerId: null,
      );
      expect(unclaimed.ownerIdOf(region), isNull);
      expect(unclaimed.regionsOwnedBy('p0'), hasLength(1));
      expect(
        unclaimed.ownerIdOf(original.regionsOwnedBy('p0').single.id),
        'p0',
      );
    });

    test('rejects unclaiming a region that contains settlements', () {
      final state = initialize();
      final region = state.regionsOwnedBy('p0').single.id;
      expect(
        () => OwnershipRules.changeRegionOwner(
          state,
          regionId: region,
          newOwnerId: null,
        ),
        throwsOwnershipError(OwnershipError.settlementsPresent),
      );
      expect(state.ownerIdOf(region), 'p0');
    });

    test('rejects assigning a region to an unknown player', () {
      final state = initialize();
      final region = state.regionsOwnedBy('p0').single.id;
      expect(
        () => OwnershipRules.changeRegionOwner(
          state,
          regionId: region,
          newOwnerId: 'ghost',
        ),
        throwsOwnershipError(OwnershipError.unknownPlayer),
      );

      final unclaimed = state.unclaimedRegions.first.id;
      expect(
        () => OwnershipRules.changeRegionOwner(
          state,
          regionId: unclaimed,
          newOwnerId: 'ghost',
        ),
        throwsOwnershipError(OwnershipError.unknownPlayer),
      );
    });

    test('exception exposes its error and message', () {
      const exception = OwnershipException(
        OwnershipError.unknownPlayer,
        'missing',
      );
      expect(exception.toString(), contains('unknownPlayer'));
      expect(exception.toString(), contains('missing'));
      expect(exception.error, OwnershipError.unknownPlayer);
    });
  });

  group('GameState territory validation', () {
    final world = WorldGenerator.generate(2026);
    final players = [
      playerState('p0', FactionId.houseValtherion),
      playerState('p1', FactionId.houseDravenhold),
    ];

    test('accepts a complete consistent set of territories', () {
      final owners = <RegionId, String?>{
        RegionId.verdantPlains: 'p0',
        RegionId.ironMountains: 'p1',
      };
      final state = GameState(
        seed: 2026,
        difficulty: GameDifficulty.medium,
        world: world,
        players: players,
        territories: territoriesFor(owners: owners),
      );
      expect(state.territories, hasLength(8));
      expect(
        state.territories.map((territory) => territory.regionId),
        RegionId.values,
      );
      expect(state.ownerIdOf(RegionId.verdantPlains), 'p0');
      expect(state.ownerIdOf(RegionId.ironMountains), 'p1');
      expect(state.ownerIdOf(RegionId.oldwood), isNull);
    });

    test('rejects duplicate player ids', () {
      expect(
        () => GameState(
          seed: 2026,
          difficulty: GameDifficulty.medium,
          world: world,
          players: [players.first, players.first],
          territories: territoriesFor(owners: const {}),
        ),
        throwsArgumentError,
      );
    });

    test('rejects missing or duplicate regions', () {
      final territories = territoriesFor(owners: const {});
      expect(
        () => GameState(
          seed: 2026,
          difficulty: GameDifficulty.medium,
          world: world,
          players: players,
          territories: territories.take(7).toList(),
        ),
        throwsArgumentError,
      );
      expect(
        () => GameState(
          seed: 2026,
          difficulty: GameDifficulty.medium,
          world: world,
          players: players,
          territories: [...territories.take(7), territories.first],
        ),
        throwsArgumentError,
      );
    });

    test('rejects unknown owners and duplicate settlement ids', () {
      final territories = territoriesFor(owners: const {});
      expect(
        () => GameState(
          seed: 2026,
          difficulty: GameDifficulty.medium,
          world: world,
          players: players,
          territories: [
            ...territories.skip(1),
            Territory(regionId: RegionId.verdantPlains, ownerId: 'ghost'),
          ],
        ),
        throwsArgumentError,
      );

      final duplicateId = Settlement(
        id: 'same-id',
        name: 'First',
        regionId: RegionId.verdantPlains,
      );
      final otherDuplicate = Settlement(
        id: 'same-id',
        name: 'Second',
        regionId: RegionId.ironMountains,
      );
      expect(
        () => GameState(
          seed: 2026,
          difficulty: GameDifficulty.medium,
          world: world,
          players: players,
          territories: [
            for (final territory in territories)
              if (territory.regionId == RegionId.verdantPlains)
                Territory(
                  regionId: RegionId.verdantPlains,
                  ownerId: 'p0',
                  settlements: [duplicateId],
                )
              else if (territory.regionId == RegionId.ironMountains)
                Territory(
                  regionId: RegionId.ironMountains,
                  ownerId: 'p1',
                  settlements: [otherDuplicate],
                )
              else
                territory,
          ],
        ),
        throwsArgumentError,
      );
    });
  });
}
