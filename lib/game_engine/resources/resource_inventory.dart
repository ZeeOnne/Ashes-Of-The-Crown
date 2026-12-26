import 'resource_type.dart';

/// Thrown when a subtraction would make one or more resources negative.
class InsufficientResourcesException implements Exception {
  InsufficientResourcesException(this.shortfall);

  /// The amount missing for each resource that could not be covered.
  final ResourceInventory shortfall;

  @override
  String toString() =>
      'InsufficientResourcesException: cannot cover $shortfall';
}

/// An immutable, typed bundle of every [ResourceType].
///
/// Inventories always contain a non-negative integer for each of the seven
/// resources. Use [ResourceInventory.fromMap] when amounts are computed, or the
/// named constructor for readable literals.
class ResourceInventory {
  factory ResourceInventory({
    required int crown,
    required int grain,
    required int timber,
    required int iron,
    required int stone,
    required int luxuryGoods,
    required int influence,
  }) {
    return ResourceInventory.fromMap({
      ResourceType.crown: crown,
      ResourceType.grain: grain,
      ResourceType.timber: timber,
      ResourceType.iron: iron,
      ResourceType.stone: stone,
      ResourceType.luxuryGoods: luxuryGoods,
      ResourceType.influence: influence,
    });
  }

  /// Creates an inventory from a complete map of resource amounts.
  ///
  /// Throws [ArgumentError] when a resource is missing or any amount is
  /// negative.
  ResourceInventory.fromMap(Map<ResourceType, int> amounts)
    : _amounts = _validate(amounts);

  /// An inventory with zero of every resource.
  ResourceInventory.zero()
    : this.fromMap({for (final type in ResourceType.values) type: 0});

  final Map<ResourceType, int> _amounts;

  static Map<ResourceType, int> _validate(Map<ResourceType, int> amounts) {
    final validated = <ResourceType, int>{};
    for (final type in ResourceType.values) {
      final amount = amounts[type];
      if (amount == null) {
        throw ArgumentError(
          'Missing amount for ${type.displayName} (${type.code}).',
        );
      }
      if (amount < 0) {
        throw ArgumentError.value(
          amount,
          type.name,
          '${type.displayName} cannot be negative.',
        );
      }
      validated[type] = amount;
    }
    return Map.unmodifiable(validated);
  }

  int get crown => _amounts[ResourceType.crown]!;
  int get grain => _amounts[ResourceType.grain]!;
  int get timber => _amounts[ResourceType.timber]!;
  int get iron => _amounts[ResourceType.iron]!;
  int get stone => _amounts[ResourceType.stone]!;
  int get luxuryGoods => _amounts[ResourceType.luxuryGoods]!;
  int get influence => _amounts[ResourceType.influence]!;

  /// Returns the amount of [type].
  int operator [](ResourceType type) => _amounts[type]!;

  /// A read-only view of every resource amount.
  Map<ResourceType, int> toMap() => _amounts;

  /// Total number of units across all resources (not value-weighted).
  int get totalUnits {
    var total = 0;
    for (final amount in _amounts.values) {
      total += amount;
    }
    return total;
  }

  /// Total economic value of this inventory, measured in Crowns.
  int get totalEconomicValue {
    var total = 0;
    for (final entry in _amounts.entries) {
      total += entry.value * entry.key.unitValue;
    }
    return total;
  }

  /// Whether this inventory can pay every amount in [cost].
  bool canAfford(ResourceInventory cost) {
    for (final type in ResourceType.values) {
      if (this[type] < cost[type]) return false;
    }
    return true;
  }

  /// Returns the resources missing to pay [cost]; all zero when affordable.
  ResourceInventory shortfall(ResourceInventory cost) {
    return ResourceInventory.fromMap({
      for (final type in ResourceType.values)
        type: this[type] < cost[type] ? cost[type] - this[type] : 0,
    });
  }

  /// Returns the sum of this inventory and [other].
  ResourceInventory add(ResourceInventory other) {
    return ResourceInventory.fromMap({
      for (final type in ResourceType.values) type: this[type] + other[type],
    });
  }

  /// Returns this inventory minus [cost].
  ///
  /// Throws [InsufficientResourcesException] when any resource would become
  /// negative; the receiver is never modified.
  ResourceInventory subtract(ResourceInventory cost) {
    final result = <ResourceType, int>{};
    final shortfall = <ResourceType, int>{};
    for (final type in ResourceType.values) {
      final remaining = this[type] - cost[type];
      if (remaining < 0) {
        shortfall[type] = -remaining;
        result[type] = 0;
      } else {
        shortfall[type] = 0;
        result[type] = remaining;
      }
    }
    if (shortfall.values.any((amount) => amount > 0)) {
      throw InsufficientResourcesException(
        ResourceInventory.fromMap(shortfall),
      );
    }
    return ResourceInventory.fromMap(result);
  }

  ResourceInventory operator +(ResourceInventory other) => add(other);

  ResourceInventory operator -(ResourceInventory other) => subtract(other);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ResourceInventory) return false;
    for (final type in ResourceType.values) {
      if (this[type] != other[type]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hashAll(ResourceType.values.map((type) => _amounts[type]));

  @override
  String toString() {
    final parts = [
      for (final type in ResourceType.values) '${type.name}: ${_amounts[type]}',
    ];
    return 'ResourceInventory(${parts.join(', ')})';
  }
}
