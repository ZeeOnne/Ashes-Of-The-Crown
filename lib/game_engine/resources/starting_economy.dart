import 'resource_inventory.dart';

/// The faction-independent starting allocation for every player.
///
/// Fairness rule: every player begins with exactly this inventory, regardless
/// of faction, doctrine, difficulty, seed, or assigned starting region. Faction
/// abilities are descriptive at setup and must never modify these amounts.
/// Changing a value here changes every faction equally.
class StartingEconomy {
  const StartingEconomy._();

  static const int treasuryCrowns = 100;
  static const int startingGrain = 50;
  static const int startingTimber = 40;
  static const int startingIron = 30;
  static const int startingStone = 30;
  static const int startingLuxuryGoods = 10;
  static const int startingInfluence = 20;

  /// The standard opening inventory shared by all factions.
  static final ResourceInventory standard = ResourceInventory(
    crown: treasuryCrowns,
    grain: startingGrain,
    timber: startingTimber,
    iron: startingIron,
    stone: startingStone,
    luxuryGoods: startingLuxuryGoods,
    influence: startingInfluence,
  );

  /// Returns the opening inventory for one new player.
  ///
  /// A fresh immutable instance is returned so callers can never share mutable
  /// state, even if the inventory type evolves.
  static ResourceInventory forNewPlayer() =>
      ResourceInventory.fromMap(standard.toMap());
}
