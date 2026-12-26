import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../world/region.dart';
import '../internal/equality.dart';

/// The resources tradable on dynamic markets.
///
/// Crown is the currency used to pay for trades and is not itself a traded
/// commodity. Influence is political and is not traded on markets.
final List<ResourceType> tradeableResources = <ResourceType>[
  ResourceType.grain,
  ResourceType.timber,
  ResourceType.iron,
  ResourceType.stone,
  ResourceType.luxuryGoods,
];

/// Whether [type] is a commodity that can be bought and sold on markets.
bool isTradeableResource(ResourceType type) =>
    tradeableResources.contains(type);

/// Base price in Crowns per unit for each tradeable resource.
///
/// These are the reference prices markets revert toward. They are fixed by
/// the catalog and shared by every region so no region starts with an
/// artificial price advantage.
int basePriceOf(ResourceType type) {
  switch (type) {
    case ResourceType.grain:
      return 2;
    case ResourceType.timber:
      return 2;
    case ResourceType.iron:
      return 3;
    case ResourceType.stone:
      return 2;
    case ResourceType.luxuryGoods:
      return 5;
    case ResourceType.crown:
    case ResourceType.influence:
      return 1;
  }
}

/// The minimum price a market will allow for one unit of [type].
int minPriceOf(ResourceType type) {
  final base = basePriceOf(type);
  return (base ~/ 4).clamp(1, base);
}

/// The maximum price a market will allow for one unit of [type].
int maxPriceOf(ResourceType type) => basePriceOf(type) * 4;

/// The market transaction fee rate, in hundredths of the transaction value.
///
/// Applied to both purchases and sales. A 5% fee means a round-trip buy then
/// sell at the same price loses money, which prevents infinite money
/// generation through market arbitrage.
const int marketFeeBasisPoints = 50;

/// Calculates the transaction fee for [value] Crowns, rounded down.
///
/// Always at least 1 Crown when the value is positive, so even tiny trades
/// carry a cost and cannot be used to manipulate prices for free.
int marketFee(int value) {
  if (value <= 0) return 0;
  final fee = (value * marketFeeBasisPoints) ~/ 100;
  return fee.clamp(1, value);
}

/// The price band for one commodity in one market.
class MarketPrice {
  const MarketPrice({
    required this.resource,
    required this.currentPrice,
    required this.basePrice,
    required this.minPrice,
    required this.maxPrice,
    required this.supply,
    required this.demand,
  });

  /// The commodity being priced.
  final ResourceType resource;

  /// Current market price in Crowns per unit.
  final int currentPrice;

  /// Reference price the market drifts back toward.
  final int basePrice;

  /// Hard lower bound on [currentPrice].
  final int minPrice;

  /// Hard upper bound on [currentPrice].
  final int maxPrice;

  /// Available stock players can buy from the market.
  final int supply;

  /// Current demand for this commodity in this region.
  final int demand;

  MarketPrice copyWith({
    ResourceType? resource,
    int? currentPrice,
    int? basePrice,
    int? minPrice,
    int? maxPrice,
    int? supply,
    int? demand,
  }) {
    return MarketPrice(
      resource: resource ?? this.resource,
      currentPrice: currentPrice ?? this.currentPrice,
      basePrice: basePrice ?? this.basePrice,
      minPrice: minPrice ?? this.minPrice,
      maxPrice: maxPrice ?? this.maxPrice,
      supply: supply ?? this.supply,
      demand: demand ?? this.demand,
    );
  }

  /// Whether the market has stock available to sell.
  bool get hasStock => supply > 0;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarketPrice &&
        other.resource == resource &&
        other.currentPrice == currentPrice &&
        other.basePrice == basePrice &&
        other.minPrice == minPrice &&
        other.maxPrice == maxPrice &&
        other.supply == supply &&
        other.demand == demand;
  }

  @override
  int get hashCode => Object.hash(
    resource,
    currentPrice,
    basePrice,
    minPrice,
    maxPrice,
    supply,
    demand,
  );

  @override
  String toString() =>
      'MarketPrice(${resource.code}: ${currentPrice} CR, stock $supply, '
      'demand $demand, bounds [$minPrice..$maxPrice])';
}

/// A single recorded market transaction.
class MarketTransaction {
  const MarketTransaction({
    required this.turn,
    required this.marketId,
    required this.resource,
    required this.type,
    required this.playerId,
    required this.quantity,
    required this.pricePerUnit,
    required this.totalValue,
    required this.fee,
  });

  /// The economic turn on which the transaction occurred.
  final int turn;

  /// The market where the transaction took place.
  final String marketId;

  /// The commodity traded.
  final ResourceType resource;

  /// Whether the player bought from or sold to the market.
  final MarketTransactionType type;

  /// The player involved in the transaction.
  final String playerId;

  /// Number of units traded.
  final int quantity;

  /// Price paid or received per unit, in Crowns.
  final int pricePerUnit;

  /// Total value before fees.
  final int totalValue;

  /// Fee charged by the market.
  final int fee;

  /// Crowns the player actually paid (buy) or received (sell).
  int get netValue {
    switch (type) {
      case MarketTransactionType.buy:
        return totalValue + fee;
      case MarketTransactionType.sell:
        return totalValue - fee;
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarketTransaction &&
        other.turn == turn &&
        other.marketId == marketId &&
        other.resource == resource &&
        other.type == type &&
        other.playerId == playerId &&
        other.quantity == quantity &&
        other.pricePerUnit == pricePerUnit &&
        other.totalValue == totalValue &&
        other.fee == fee;
  }

  @override
  int get hashCode => Object.hash(
    turn,
    marketId,
    resource,
    type,
    playerId,
    quantity,
    pricePerUnit,
    totalValue,
    fee,
  );

  @override
  String toString() =>
      'MarketTransaction(${type.name}, $quantity ${resource.code} @ '
      '${pricePerUnit} CR, player $playerId, turn $turn)';
}

/// Whether a market transaction was a purchase from or sale to the market.
enum MarketTransactionType { buy, sell }

/// A snapshot of one price point in a market's history.
class MarketPriceSnapshot {
  const MarketPriceSnapshot({
    required this.turn,
    required this.resource,
    required this.price,
    required this.supply,
    required this.demand,
  });

  final int turn;
  final ResourceType resource;
  final int price;
  final int supply;
  final int demand;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarketPriceSnapshot &&
        other.turn == turn &&
        other.resource == resource &&
        other.price == price &&
        other.supply == supply &&
        other.demand == demand;
  }

  @override
  int get hashCode => Object.hash(turn, resource, price, supply, demand);

  @override
  String toString() =>
      'MarketPriceSnapshot(turn: $turn, ${resource.code}: $price CR, '
      'stock $supply, demand $demand)';
}

/// A read-only view of one market for the UI.
class MarketSnapshot {
  const MarketSnapshot({
    required this.marketId,
    required this.regionId,
    required this.regionName,
    required this.prices,
  });

  final String marketId;
  final RegionId regionId;
  final String regionName;
  final Map<ResourceType, MarketPrice> prices;

  /// The tradeable resources with a price entry, in catalog order.
  List<ResourceType> get tradeableResources {
    return [
      for (final type in tradeableResources)
        if (prices.containsKey(type)) type,
    ];
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarketSnapshot &&
        other.marketId == marketId &&
        other.regionId == regionId &&
        mapEquals(other.prices, prices);
  }

  @override
  int get hashCode =>
      Object.hash(marketId, regionId, Object.hashAll(prices.entries));

  @override
  String toString() => 'MarketSnapshot($marketId, ${regionId.name})';
}

/// The complete state of every regional market.
class MarketState {
  const MarketState({this.markets = const <String, Market>{}});

  /// All markets keyed by market id (the region name).
  final Map<String, Market> markets;

  /// Returns the market for [regionId], creating a default one if absent.
  Market marketFor(RegionId regionId) {
    final key = regionId.name;
    return markets.putIfAbsent(key, () => Market.defaultFor(regionId));
  }

  /// Returns a read-only snapshot of every market.
  List<MarketSnapshot> snapshots() {
    return [
      for (final entry in markets.entries)
        MarketSnapshot(
          marketId: entry.key,
          regionId: _regionIdOf(entry.key),
          regionName: _regionNameOf(entry.key),
          prices: entry.value.prices,
        ),
    ];
  }

  MarketState copyWith({Map<String, Market>? markets}) {
    return MarketState(markets: markets ?? this.markets);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarketState && mapEquals(other.markets, markets);
  }

  @override
  int get hashCode => Object.hashAll(markets.entries);

  @override
  String toString() => 'MarketState(markets: ${markets.length})';
}

/// One regional market.
///
/// Each market tracks prices, stock, demand and transaction history for the
/// tradeable resources of one region. Markets are independent: a region's
/// scarcity does not directly move another region's prices.
class Market {
  const Market({
    required this.marketId,
    required this.regionId,
    required this.prices,
    this.transactions = const <MarketTransaction>[],
    this.priceHistory = const <MarketPriceSnapshot>[],
  });

  /// Unique identifier for this market (the region name).
  final String marketId;

  /// The region this market serves.
  final RegionId regionId;

  /// Current price and stock for every tradeable resource.
  final Map<ResourceType, MarketPrice> prices;

  /// Transactions recorded this economic round, cleared at resolution.
  final List<MarketTransaction> transactions;

  /// Historical price snapshots, one per resource per resolved round.
  final List<MarketPriceSnapshot> priceHistory;

  /// Returns the price entry for [resource], or a default entry if none.
  MarketPrice priceOf(ResourceType resource) {
    return prices[resource] ?? _defaultPrice(resource);
  }

  /// Returns the available stock of [resource].
  int stockOf(ResourceType resource) => priceOf(resource).supply;

  /// Returns the current price of [resource].
  int currentPriceOf(ResourceType resource) => priceOf(resource).currentPrice;

  Market copyWith({
    String? marketId,
    RegionId? regionId,
    Map<ResourceType, MarketPrice>? prices,
    List<MarketTransaction>? transactions,
    List<MarketPriceSnapshot>? priceHistory,
  }) {
    return Market(
      marketId: marketId ?? this.marketId,
      regionId: regionId ?? this.regionId,
      prices: prices ?? this.prices,
      transactions: transactions ?? this.transactions,
      priceHistory: priceHistory ?? this.priceHistory,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Market &&
        other.marketId == marketId &&
        other.regionId == regionId &&
        mapEquals(other.prices, prices) &&
        listEquals(other.transactions, transactions) &&
        listEquals(other.priceHistory, priceHistory);
  }

  @override
  int get hashCode => Object.hash(
    marketId,
    regionId,
    Object.hashAll(prices.entries),
    Object.hashAll(transactions),
    Object.hashAll(priceHistory),
  );

  @override
  String toString() => 'Market($marketId, ${regionId.name})';

  /// Builds a default market for [regionId] using catalog base prices.
  static Market defaultFor(RegionId regionId) {
    final prices = <ResourceType, MarketPrice>{};
    for (final type in tradeableResources) {
      final base = basePriceOf(type);
      prices[type] = MarketPrice(
        resource: type,
        currentPrice: base,
        basePrice: base,
        minPrice: minPriceOf(type),
        maxPrice: maxPriceOf(type),
        supply: 10,
        demand: 10,
      );
    }
    return Market(marketId: regionId.name, regionId: regionId, prices: prices);
  }
}

MarketPrice _defaultPrice(ResourceType resource) {
  final base = basePriceOf(resource);
  return MarketPrice(
    resource: resource,
    currentPrice: base,
    basePrice: base,
    minPrice: minPriceOf(resource),
    maxPrice: maxPriceOf(resource),
    supply: 0,
    demand: 0,
  );
}

RegionId _regionIdOf(String marketId) {
  for (final region in RegionId.values) {
    if (region.name == marketId) return region;
  }
  return RegionId.imperialHeartlands;
}

String _regionNameOf(String marketId) {
  for (final region in RegionId.values) {
    if (region.name == marketId) return region.displayName;
  }
  return marketId;
}
