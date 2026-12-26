import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ResourceType', () {
    test('defines the seven resources in canonical order', () {
      expect(ResourceType.values, [
        ResourceType.crown,
        ResourceType.grain,
        ResourceType.timber,
        ResourceType.iron,
        ResourceType.stone,
        ResourceType.luxuryGoods,
        ResourceType.influence,
      ]);
    });

    test('exposes display names, codes, and positive unit values', () {
      expect(ResourceType.crown.displayName, 'Crown');
      expect(ResourceType.crown.code, 'CR');
      expect(ResourceType.luxuryGoods.displayName, 'Luxury Goods');

      final codes = ResourceType.values.map((type) => type.code).toSet();
      expect(codes, hasLength(ResourceType.values.length));
      for (final type in ResourceType.values) {
        expect(type.displayName, isNotEmpty);
        expect(type.code, isNotEmpty);
        expect(type.unitValue, greaterThan(0));
      }
    });
  });

  group('ResourceInventory', () {
    ResourceInventory sample() => ResourceInventory(
      crown: 100,
      grain: 50,
      timber: 40,
      iron: 30,
      stone: 30,
      luxuryGoods: 10,
      influence: 20,
    );

    test('stores typed amounts and exposes them by name and index', () {
      final inventory = sample();

      expect(inventory.crown, 100);
      expect(inventory.grain, 50);
      expect(inventory.timber, 40);
      expect(inventory.iron, 30);
      expect(inventory.stone, 30);
      expect(inventory.luxuryGoods, 10);
      expect(inventory.influence, 20);

      for (final type in ResourceType.values) {
        expect(inventory[type], inventory.toMap()[type]);
      }
    });

    test('zero inventory has no units and no economic value', () {
      final zero = ResourceInventory.zero();

      expect(zero.totalUnits, 0);
      expect(zero.totalEconomicValue, 0);
      for (final type in ResourceType.values) {
        expect(zero[type], 0);
      }
    });

    test('fromMap accepts a complete non-negative map', () {
      final amounts = {
        for (final type in ResourceType.values) type: type.index + 1,
      };
      final inventory = ResourceInventory.fromMap(amounts);

      for (final type in ResourceType.values) {
        expect(inventory[type], type.index + 1);
      }
    });

    test('rejects negative amounts from every constructor', () {
      for (final type in ResourceType.values) {
        final amounts = {for (final other in ResourceType.values) other: 1}
          ..[type] = -1;
        expect(
          () => ResourceInventory.fromMap(amounts),
          throwsArgumentError,
          reason: 'fromMap should reject negative ${type.name}',
        );
      }

      expect(
        () => ResourceInventory(
          crown: -1,
          grain: 0,
          timber: 0,
          iron: 0,
          stone: 0,
          luxuryGoods: 0,
          influence: 0,
        ),
        throwsArgumentError,
      );
    });

    test('rejects maps that omit any resource type', () {
      for (final type in ResourceType.values) {
        final amounts = {for (final other in ResourceType.values) other: 1}
          ..remove(type);
        expect(
          () => ResourceInventory.fromMap(amounts),
          throwsArgumentError,
          reason: 'fromMap should require ${type.name}',
        );
      }
      expect(() => ResourceInventory.fromMap(const {}), throwsArgumentError);
    });

    test('toMap is read-only', () {
      final inventory = sample();
      expect(
        () => inventory.toMap()[ResourceType.crown] = 999,
        throwsUnsupportedError,
      );
    });

    test('totalUnits and totalEconomicValue are computed correctly', () {
      final inventory = sample();

      expect(inventory.totalUnits, 280);
      // 100*1 + 50*2 + 40*2 + 30*3 + 30*2 + 10*5 + 20*4
      expect(inventory.totalEconomicValue, 560);
    });

    test('add and + sum inventories without mutating operands', () {
      final a = ResourceInventory.zero();
      final b = ResourceInventory(
        crown: 10,
        grain: 2,
        timber: 3,
        iron: 4,
        stone: 5,
        luxuryGoods: 6,
        influence: 7,
      );

      final sum = a + b;
      expect(sum, b);
      expect(a, ResourceInventory.zero());
      expect(b.crown, 10);
      expect(b.add(a), b);
    });

    test('subtract and - remove costs without mutating operands', () {
      final inventory = sample();
      final cost = ResourceInventory(
        crown: 30,
        grain: 10,
        timber: 5,
        iron: 5,
        stone: 0,
        luxuryGoods: 2,
        influence: 4,
      );

      final remaining = inventory - cost;
      expect(remaining.crown, 70);
      expect(remaining.grain, 40);
      expect(remaining.timber, 35);
      expect(remaining.iron, 25);
      expect(remaining.stone, 30);
      expect(remaining.luxuryGoods, 8);
      expect(remaining.influence, 16);
      expect(inventory, sample());
    });

    test('subtract throws InsufficientResourcesException with shortfall', () {
      final inventory = sample();
      final cost = ResourceInventory(
        crown: 100,
        grain: 51,
        timber: 0,
        iron: 35,
        stone: 30,
        luxuryGoods: 0,
        influence: 21,
      );

      try {
        inventory.subtract(cost);
        fail('Expected InsufficientResourcesException');
      } on InsufficientResourcesException catch (error) {
        expect(error.shortfall.grain, 1);
        expect(error.shortfall.iron, 5);
        expect(error.shortfall.influence, 1);
        expect(error.shortfall.crown, 0);
        expect(error.shortfall.stone, 0);
        expect(error.toString(), contains('InsufficientResourcesException'));
      }
    });

    test('canAfford reports whether a cost can be paid', () {
      final inventory = sample();
      expect(
        inventory.canAfford(
          ResourceInventory(
            crown: 100,
            grain: 50,
            timber: 40,
            iron: 30,
            stone: 30,
            luxuryGoods: 10,
            influence: 20,
          ),
        ),
        isTrue,
      );
      expect(
        inventory.canAfford(
          ResourceInventory(
            crown: 101,
            grain: 0,
            timber: 0,
            iron: 0,
            stone: 0,
            luxuryGoods: 0,
            influence: 0,
          ),
        ),
        isFalse,
      );
    });

    test('implements value equality and hashCode', () {
      final a = sample();
      final b = sample();
      final c = ResourceInventory.fromMap(a.toMap());

      expect(a, b);
      expect(a, c);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(ResourceInventory.zero()));
      expect(a == Object(), isFalse);
    });
  });

  group('StartingEconomy', () {
    test('standard allocation has the expected value and positive amounts', () {
      final standard = StartingEconomy.standard;

      expect(standard.crown, StartingEconomy.treasuryCrowns);
      expect(standard.crown, 100);
      expect(standard.totalEconomicValue, 560);
      for (final type in ResourceType.values) {
        expect(standard[type], greaterThan(0));
      }
    });

    test('forNewPlayer returns an equal, independent inventory', () {
      final first = StartingEconomy.forNewPlayer();
      final second = StartingEconomy.forNewPlayer();

      expect(first, StartingEconomy.standard);
      expect(second, first);
      expect(identical(first, second), isFalse);
    });
  });
}
