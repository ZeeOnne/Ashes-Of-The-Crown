import '../buildings/building.dart';
import '../economy/domain_economy.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';

/// Aggregate, read-only statistics for one player's domain.
///
/// Values are derived from the domain's resource inventory, owned regions,
/// and settlements. [assetValue] is the cumulative catalog value of building
/// construction and upgrades; [totalEconomicValue] adds that asset value to
/// the liquid [ResourceInventory.totalEconomicValue].
class DomainStatistics {
  const DomainStatistics({
    required this.regionCount,
    required this.settlementCount,
    required this.buildingCount,
    required this.buildingLevels,
    required this.developmentLevel,
    required this.defence,
    required this.researchCapacity,
    required this.assetValue,
    required this.totalEconomicValue,
  });

  factory DomainStatistics.calculate({
    required ResourceInventory resources,
    required List<Region> regions,
    required Iterable<Settlement> settlements,
  }) {
    var settlementCount = 0;
    var developmentLevel = 0;
    for (final settlement in settlements) {
      settlementCount++;
      developmentLevel += settlement.developmentLevel;
    }
    final assetValue = EconomyCalculator.assetValueOf(settlements);
    return DomainStatistics(
      regionCount: regions.length,
      settlementCount: settlementCount,
      buildingCount: EconomyCalculator.buildingCountOf(settlements),
      buildingLevels: EconomyCalculator.buildingLevelsOf(settlements),
      developmentLevel: developmentLevel,
      defence: EconomyCalculator.defenceOf(settlements),
      researchCapacity: EconomyCalculator.researchCapacityOf(settlements),
      assetValue: assetValue,
      totalEconomicValue: resources.totalEconomicValue + assetValue,
    );
  }

  final int regionCount;
  final int settlementCount;
  final int buildingCount;

  /// Combined development levels of every building in the domain.
  final int buildingLevels;

  /// Sum of settlement development levels (each settlement counts its base 1
  /// plus building levels).
  final int developmentLevel;

  /// Total defensive value from Fortresses.
  final int defence;

  /// Total research capacity from Universities. No research effect is active.
  final int researchCapacity;

  /// Cumulative catalog value of buildings in the domain.
  final int assetValue;

  /// Liquid resource value plus building asset value, in Crowns.
  final int totalEconomicValue;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DomainStatistics &&
        other.regionCount == regionCount &&
        other.settlementCount == settlementCount &&
        other.buildingCount == buildingCount &&
        other.buildingLevels == buildingLevels &&
        other.developmentLevel == developmentLevel &&
        other.defence == defence &&
        other.researchCapacity == researchCapacity &&
        other.assetValue == assetValue &&
        other.totalEconomicValue == totalEconomicValue;
  }

  @override
  int get hashCode => Object.hash(
    regionCount,
    settlementCount,
    buildingCount,
    buildingLevels,
    developmentLevel,
    defence,
    researchCapacity,
    assetValue,
    totalEconomicValue,
  );

  @override
  String toString() =>
      'DomainStatistics(regions: $regionCount, settlements: $settlementCount, '
      'buildings: $buildingCount, development: $developmentLevel, '
      'defence: $defence, research: $researchCapacity, '
      'totalEconomicValue: $totalEconomicValue)';
}

/// Immutable snapshot of one player's independent domain.
///
/// Contains the treasury and resource inventory, owned regions and
/// settlements, buildings and development levels, production and maintenance
/// information, and aggregate domain statistics. Obtained from
/// `GameState.domainOf`.
class PlayerDomain {
  PlayerDomain({
    required this.playerId,
    required this.resources,
    required List<Region> regions,
    required List<Settlement> settlements,
    required this.economy,
    required this.statistics,
  }) : regions = List.unmodifiable(regions),
       settlements = List.unmodifiable(settlements);

  final String playerId;

  /// Complete resource inventory, including Crowns (the treasury).
  final ResourceInventory resources;

  /// Owned regions in canonical world order.
  final List<Region> regions;

  /// Settlements in the owned regions, in canonical region order.
  final List<Settlement> settlements;

  /// Production, maintenance, and market income for the next cycle.
  final DomainEconomy economy;

  /// Aggregate statistics for this domain.
  final DomainStatistics statistics;

  /// Current treasury in Crowns.
  int get treasury => resources.crown;

  /// Every building in the domain, in settlement and canonical building order.
  List<Building> get buildings => [
    for (final settlement in settlements) ...settlement.buildings,
  ];

  /// Combined liquid and building asset value, in Crowns.
  int get totalEconomicValue => statistics.totalEconomicValue;

  /// Whether this domain owns [regionId].
  bool ownsRegion(RegionId regionId) {
    for (final region in regions) {
      if (region.id == regionId) return true;
    }
    return false;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayerDomain &&
        other.playerId == playerId &&
        other.resources == resources &&
        listEquals(other.regions, regions) &&
        listEquals(other.settlements, settlements) &&
        other.economy == economy &&
        other.statistics == statistics;
  }

  @override
  int get hashCode => Object.hash(
    playerId,
    resources,
    Object.hashAll(regions),
    Object.hashAll(settlements),
    economy,
    statistics,
  );

  @override
  String toString() =>
      'PlayerDomain($playerId, regions: ${regions.length}, '
      'settlements: ${settlements.length}, treasury: $treasury)';
}
