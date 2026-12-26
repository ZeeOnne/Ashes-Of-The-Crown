import '../buildings/building_catalog.dart';
import 'economic_events.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../world/region.dart';
import '../world/world.dart';
import 'market.dart';

/// Errors returned by market operations.
enum MarketError {
  unknownMarket,
  unknownResource,
  insufficientStock,
  insufficientFunds,
  invalidQuantity,
  unaffordable,
  priceOutOfBounds,
}

/// Thrown when a market operation is invalid.
class MarketException implements Exception {
  const MarketException(this.error, this.message);

  final MarketError error;
  final String message;

  @override
  String toString() => 'MarketException(${error.name}): $message';
}

/// Deterministic market rules.
///
/// All methods are pure: they receive an immutable [MarketState] (and the
/// current game state for affordability) and return a new one, leaving the
/// original unchanged. Invalid operations throw [MarketException] and leave
/// state unchanged.
///
/// Price adjustments are integer-only and fully deterministic: the same
/// market state, transactions, seed and turn always produce the same prices.
class MarketRules {
  const MarketRules._();

  // ---------------------------------------------------------------------
  // Buying and selling

  /// Buys [quantity] units of [resource] from [marketId] on behalf of
  /// [playerId] at the current market price.
  ///
  /// Deducts Crowns (price plus fee) from the player and adds the resource to
  /// their inventory, while reducing market stock. The entire transfer is
  /// atomic: if the player cannot afford it or the market lacks stock, the
  /// state is unchanged and [MarketException] is thrown.
  static GameState buyFromMarket({
    required GameState state,
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
    required int turn,
  }) {
    _requireTradeable(resource);
    _requirePlayer(state, playerId);
    if (quantity < 1) {
      throw const MarketException(
        MarketError.invalidQuantity,
        'Purchase quantity must be at least one.',
      );
    }
    final market = _findMarket(state, marketId);
    final price = market.priceOf(resource);
    if (!price.hasStock || price.supply < quantity) {
      throw MarketException(
        MarketError.insufficientStock,
        'The ${regionDisplayName(state, marketId)} market has only '
        '${price.supply} ${resource.displayName} in stock.',
      );
    }
    final unitPrice = price.currentPrice;
    final totalValue = unitPrice * quantity;
    final fee = marketFee(totalValue);
    final cost = totalValue + fee;
    final player = state.playerById(playerId)!;
    if (!player.resources.canAfford(_crowns(cost))) {
      throw MarketException(
        MarketError.insufficientFunds,
        '${player.displayName} cannot afford $quantity ${resource.displayName} '
        'at $unitPrice CR each plus a $fee CR fee ($cost CR total).',
      );
    }

    final updatedPlayer = player.copyWith(
      resources: player.resources
          .subtract(_crowns(cost))
          .add(
            ResourceInventory.fromMap(
              {for (final t in ResourceType.values) t: 0}
                ..[resource] = quantity,
            ),
          ),
    );
    final updatedPrice = price.copyWith(supply: price.supply - quantity);
    final updatedMarket = market.copyWith(
      prices: {...market.prices, resource: updatedPrice},
      transactions: [
        ...market.transactions,
        MarketTransaction(
          turn: turn,
          marketId: marketId,
          resource: resource,
          type: MarketTransactionType.buy,
          playerId: playerId,
          quantity: quantity,
          pricePerUnit: unitPrice,
          totalValue: totalValue,
          fee: fee,
        ),
      ],
    );
    return _applyMarket(state, marketId, updatedMarket, updatedPlayer);
  }

  /// Sells [quantity] units of [resource] to [marketId] on behalf of
  /// [playerId] at the current market price.
  ///
  /// Adds Crowns (price minus fee) to the player and removes the resource from
  /// their inventory, while increasing market stock. Atomic on failure.
  static GameState sellToMarket({
    required GameState state,
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
    required int turn,
  }) {
    _requireTradeable(resource);
    _requirePlayer(state, playerId);
    if (quantity < 1) {
      throw const MarketException(
        MarketError.invalidQuantity,
        'Sale quantity must be at least one.',
      );
    }
    final player = state.playerById(playerId)!;
    if (player.resources[resource] < quantity) {
      throw MarketException(
        MarketError.insufficientStock,
        '${player.displayName} has only ${player.resources[resource]} '
        '${resource.displayName} to sell.',
      );
    }
    final market = _findMarket(state, marketId);
    final price = market.priceOf(resource);
    final unitPrice = price.currentPrice;
    final totalValue = unitPrice * quantity;
    final fee = marketFee(totalValue);
    final proceeds = totalValue - fee;

    final updatedPlayer = player.copyWith(
      resources: player.resources
          .subtract(
            ResourceInventory.fromMap(
              {for (final t in ResourceType.values) t: 0}
                ..[resource] = quantity,
            ),
          )
          .add(_crowns(proceeds)),
    );
    final updatedPrice = price.copyWith(supply: price.supply + quantity);
    final updatedMarket = market.copyWith(
      prices: {...market.prices, resource: updatedPrice},
      transactions: [
        ...market.transactions,
        MarketTransaction(
          turn: turn,
          marketId: marketId,
          resource: resource,
          type: MarketTransactionType.sell,
          playerId: playerId,
          quantity: quantity,
          pricePerUnit: unitPrice,
          totalValue: totalValue,
          fee: fee,
        ),
      ],
    );
    return _applyMarket(state, marketId, updatedMarket, updatedPlayer);
  }

  // ---------------------------------------------------------------------
  // Price adjustment

  /// Adjusts every market's prices deterministically based on this round's
  /// transactions, supply and demand, production, consumption and economic
  /// events.
  ///
  /// Prices never leave their [minPrice]..[maxPrice] bounds and can move by
  /// at most [maxPriceChangePercent] percent per round, preventing market
  /// manipulation and infinite money generation.
  static MarketState adjustPrices({
    required MarketState marketState,
    required GameState state,
    required int turn,
    required List<EconomicEvent> events,
  }) {
    var updated = marketState;
    for (final market in updated.markets.values) {
      final region = state.world.regionById(market.regionId);
      var newPrices = <ResourceType, MarketPrice>{};
      for (final resource in tradeableResources) {
        final price = market.priceOf(resource);
        newPrices[resource] = _adjustedPrice(
          price: price,
          market: market,
          resource: resource,
          state: state,
          region: region,
          turn: turn,
          events: events,
        );
      }
      // Snapshot this round's prices before clearing transactions.
      final snapshots = <MarketPriceSnapshot>[
        for (final resource in tradeableResources)
          MarketPriceSnapshot(
            turn: turn,
            resource: resource,
            price: newPrices[resource]!.currentPrice,
            supply: newPrices[resource]!.supply,
            demand: newPrices[resource]!.demand,
          ),
      ];
      updated = updated.copyWith(
        markets: {
          ...updated.markets,
          market.marketId: market.copyWith(
            prices: newPrices,
            priceHistory: [...market.priceHistory, ...snapshots],
            transactions: const <MarketTransaction>[],
          ),
        },
      );
    }
    return updated;
  }

  static MarketPrice _adjustedPrice({
    required MarketPrice price,
    required Market market,
    required ResourceType resource,
    required GameState state,
    required Region region,
    required int turn,
    required List<EconomicEvent> events,
  }) {
    final base = price.basePrice;
    final supply = price.supply;
    final demand = price.demand;

    // 1. Supply/demand pressure. Shortages raise prices; surpluses lower them.
    int imbalance = demand - supply;
    var pressure = 0;
    if (demand > 0) {
      pressure = (imbalance * 100) ~/ demand;
    } else if (supply > 0) {
      pressure = -100; // oversupplied with no recorded demand
    }

    // 2. Transaction pressure: net buying this round pushes prices up.
    var netBought = 0;
    for (final tx in market.transactions) {
      if (tx.resource != resource) continue;
      if (tx.type == MarketTransactionType.buy) {
        netBought += tx.quantity;
      } else {
        netBought -= tx.quantity;
      }
    }
    var transactionPressure = 0;
    if (supply > 0) {
      transactionPressure = (netBought * 100) ~/ supply;
    }

    // 3. Regional production/consumption from buildings.
    var production = 0;
    var consumption = 0;
    for (final territory in state.territories) {
      if (territory.ownerId == null) continue;
      for (final settlement in territory.settlements) {
        for (final building in settlement.buildings) {
          final level = BuildingCatalog.levelOf(building);
          production += level.production[resource];
          consumption += level.maintenance[resource];
        }
      }
    }
    var flowPressure = 0;
    final netProduction = production - consumption;
    if (demand > 0) {
      flowPressure = (netProduction * 100) ~/ demand;
    }

    // 4. Economic event modifiers.
    var eventPressure = 0;
    for (final event in events) {
      if (event.regionId != null && event.regionId != market.regionId) {
        continue;
      }
      eventPressure += event.pricePressure(resource);
    }

    // Total percentage pressure, capped to prevent manipulation spikes.
    var totalPercent =
        pressure + transactionPressure - flowPressure + eventPressure;
    totalPercent = totalPercent.clamp(
      -maxPriceChangePercent,
      maxPriceChangePercent,
    );

    // Apply the adjustment as an integer percentage of the base price.
    var adjustment = (base * totalPercent) ~/ 100;

    // Mean reversion: drift partway back toward base price each round so
    // temporary shocks do not permanently distort markets.
    final reversion = (base - price.currentPrice) ~/ 4;
    adjustment += reversion;

    var newPrice = price.currentPrice + adjustment;
    newPrice = newPrice.clamp(price.minPrice, price.maxPrice);

    return price.copyWith(currentPrice: newPrice);
  }

  /// Maximum percent a price may move in a single round.
  static const int maxPriceChangePercent = 25;

  // ---------------------------------------------------------------------
  // Stock replenishment

  /// Replenishes market stock each round from regional production and a base
  /// trading volume, capped at [maxStockPerResource].
  static MarketState replenishStock({
    required MarketState marketState,
    required GameState state,
  }) {
    var updated = marketState;
    for (final market in updated.markets.values) {
      final region = state.world.regionById(market.regionId);
      var newPrices = <ResourceType, MarketPrice>{};
      for (final resource in tradeableResources) {
        final price = market.priceOf(resource);
        var added = 0;
        // A share of regional production enters the market.
        var production = 0;
        for (final territory in state.territories) {
          for (final settlement in territory.settlements) {
            if (settlement.regionId != market.regionId) continue;
            for (final building in settlement.buildings) {
              production += BuildingCatalog.levelOf(building)
                  .production[resource];
            }
          }
        }
        added += (production * marketSupplyShare) ~/ 100;
        // Base regional trading volume.
        added += baseStockReplenishment;
        var newSupply = price.supply + added;
        newSupply = newSupply.clamp(0, maxStockPerResource);
        newPrices[resource] = price.copyWith(supply: newSupply);
      }
      updated = updated.copyWith(
        markets: {
          ...updated.markets,
          market.marketId: market.copyWith(prices: newPrices),
        },
      );
    }
    return updated;
  }

  /// Share of regional production (percent) that enters the market each round.
  static const int marketSupplyShare = 20;

  /// Base units of stock added to each resource each round.
  static const int baseStockReplenishment = 2;

  /// Maximum stock per resource per market.
  static const int maxStockPerResource = 100;

  // ---------------------------------------------------------------------
  // Previews (non-throwing assessments)

  /// Whether [buyFromMarket] would succeed, with the total cost including fee.
  static ({bool affordable, int unitPrice, int totalValue, int fee, int cost})
  assessBuy({
    required GameState state,
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) {
    try {
      _requireTradeable(resource);
      final player = state.playerById(playerId);
      if (player == null) {
        return (
          affordable: false,
          unitPrice: 0,
          totalValue: 0,
          fee: 0,
          cost: 0,
        );
      }
      final market = state.economicState.markets.markets[marketId];
      if (market == null) {
        return (
          affordable: false,
          unitPrice: 0,
          totalValue: 0,
          fee: 0,
          cost: 0,
        );
      }
      final price = market.priceOf(resource);
      if (quantity < 1 || price.supply < quantity) {
        return (
          affordable: false,
          unitPrice: price.currentPrice,
          totalValue: 0,
          fee: 0,
          cost: 0,
        );
      }
      final unitPrice = price.currentPrice;
      final totalValue = unitPrice * quantity;
      final fee = marketFee(totalValue);
      final cost = totalValue + fee;
      return (
        affordable: player.resources.canAfford(_crowns(cost)),
        unitPrice: unitPrice,
        totalValue: totalValue,
        fee: fee,
        cost: cost,
      );
    } on MarketException {
      return (affordable: false, unitPrice: 0, totalValue: 0, fee: 0, cost: 0);
    }
  }

  /// Whether [sellToMarket] would succeed, with the net proceeds after fee.
  static ({
    bool affordable,
    int unitPrice,
    int totalValue,
    int fee,
    int proceeds,
  })
  assessSell({
    required GameState state,
    required String playerId,
    required String marketId,
    required ResourceType resource,
    required int quantity,
  }) {
    try {
      _requireTradeable(resource);
      final player = state.playerById(playerId);
      if (player == null) {
        return (
          affordable: false,
          unitPrice: 0,
          totalValue: 0,
          fee: 0,
          proceeds: 0,
        );
      }
      final market = state.economicState.markets.markets[marketId];
      if (market == null) {
        return (
          affordable: false,
          unitPrice: 0,
          totalValue: 0,
          fee: 0,
          proceeds: 0,
        );
      }
      final unitPrice = market.priceOf(resource).currentPrice;
      if (quantity < 1 || player.resources[resource] < quantity) {
        return (
          affordable: false,
          unitPrice: unitPrice,
          totalValue: 0,
          fee: 0,
          proceeds: 0,
        );
      }
      final totalValue = unitPrice * quantity;
      final fee = marketFee(totalValue);
      final proceeds = totalValue - fee;
      return (
        affordable: true,
        unitPrice: unitPrice,
        totalValue: totalValue,
        fee: fee,
        proceeds: proceeds,
      );
    } on MarketException {
      return (
        affordable: false,
        unitPrice: 0,
        totalValue: 0,
        fee: 0,
        proceeds: 0,
      );
    }
  }

  // ---------------------------------------------------------------------
  // Internals

  static GameState _applyMarket(
    GameState state,
    String marketId,
    Market updatedMarket,
    PlayerState updatedPlayer,
  ) {
    final markets = {...state.economicState.markets.markets}
      ..[marketId] = updatedMarket;
    final players = state.players.map((p) {
      if (p.id == updatedPlayer.id) return updatedPlayer;
      return p;
    }).toList();
    return state.copyWith(
      players: List.unmodifiable(players),
      economicState: state.economicState.copyWith(
        markets: state.economicState.markets.markets == markets
            ? state.economicState.markets
            : MarketState(markets: markets),
      ),
    );
  }

  static Market _findMarket(GameState state, String marketId) {
    final market = state.economicState.markets.markets[marketId];
    if (market == null) {
      throw MarketException(
        MarketError.unknownMarket,
        'Market "$marketId" does not exist.',
      );
    }
    return market;
  }

  static void _requireTradeable(ResourceType resource) {
    if (!isTradeableResource(resource)) {
      throw const MarketException(
        MarketError.unknownResource,
        'This resource cannot be traded on markets.',
      );
    }
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw MarketException(
        MarketError.insufficientFunds,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

  static ResourceInventory _crowns(int amount) {
    return ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[ResourceType.crown] = amount,
    );
  }

  static String regionDisplayName(GameState state, String marketId) {
    final region = state.world.regionByIdOrNull(marketId);
    return region?.displayName ?? marketId;
  }
}

extension _WorldRegionById on World {
  RegionId regionByIdOrNull(String name) {
    for (final region in regions) {
      if (region.name == name) return region.id;
    }
    return RegionId.imperialHeartlands;
  }
}
