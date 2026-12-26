import '../buildings/building_catalog.dart';
import '../resources/resource_inventory.dart';
import '../settlements/settlement.dart';

/// Deterministic production, upkeep, and commercial income of a domain.
///
/// Computed from the owner's settlements and their buildings by
/// `EconomyCalculator`; it holds no mutable state and applies no doctrine or
/// region bonuses in this milestone.
class DomainEconomy {
  const DomainEconomy({
    required this.production,
    required this.maintenance,
    required this.marketIncome,
  });

  /// Total resources produced by all buildings per economic cycle.
  final ResourceInventory production;

  /// Total resources consumed by all buildings per economic cycle.
  final ResourceInventory maintenance;

  /// Total Crown income from Markets and Ports, applied after maintenance.
  final int marketIncome;

  bool get isEmpty =>
      production.totalUnits == 0 &&
      maintenance.totalUnits == 0 &&
      marketIncome == 0;

  /// Resources missing to pay [maintenance] in the next economic cycle after
  /// adding [production] to [resources]. All zero when upkeep is covered.
  ///
  /// Market income is not counted here because the economic cycle applies it
  /// only after maintenance has been paid.
  ResourceInventory maintenanceShortfall(ResourceInventory resources) =>
      resources.add(production).shortfall(maintenance);

  /// Whether [resources] plus [production] cover [maintenance] in full.
  bool canSustain(ResourceInventory resources) =>
      maintenanceShortfall(resources).totalUnits == 0;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DomainEconomy &&
        other.production == production &&
        other.maintenance == maintenance &&
        other.marketIncome == marketIncome;
  }

  @override
  int get hashCode => Object.hash(production, maintenance, marketIncome);

  @override
  String toString() =>
      'DomainEconomy(production: $production, maintenance: $maintenance, '
      'marketIncome: $marketIncome)';
}

/// Pure calculation helpers shared by domains, rules, and the economic cycle.
///
/// All rules for aggregating building data live here and in
/// [BuildingCatalog], never inside player or settlement models.
class EconomyCalculator {
  const EconomyCalculator._();

  /// Sums production, maintenance, and market income across [settlements].
  static DomainEconomy summarize(Iterable<Settlement> settlements) {
    var production = ResourceInventory.zero();
    var maintenance = ResourceInventory.zero();
    var marketIncome = 0;
    for (final settlement in settlements) {
      for (final building in settlement.buildings) {
        final level = BuildingCatalog.levelOf(building);
        production = production.add(level.production);
        maintenance = maintenance.add(level.maintenance);
        marketIncome += level.marketIncome;
      }
    }
    return DomainEconomy(
      production: production,
      maintenance: maintenance,
      marketIncome: marketIncome,
    );
  }

  /// Total resources produced per cycle by [settlements].
  static ResourceInventory productionOf(Iterable<Settlement> settlements) =>
      summarize(settlements).production;

  /// Total resources consumed per cycle by [settlements].
  static ResourceInventory maintenanceOf(Iterable<Settlement> settlements) =>
      summarize(settlements).maintenance;

  /// Total Crown market income per cycle from [settlements].
  static int marketIncomeOf(Iterable<Settlement> settlements) =>
      summarize(settlements).marketIncome;

  /// Total defensive value contributed by buildings in [settlements].
  static int defenceOf(Iterable<Settlement> settlements) {
    var total = 0;
    for (final settlement in settlements) {
      for (final building in settlement.buildings) {
        total += BuildingCatalog.defenceOf(building);
      }
    }
    return total;
  }

  /// Total research capacity contributed by buildings in [settlements].
  static int researchCapacityOf(Iterable<Settlement> settlements) {
    var total = 0;
    for (final settlement in settlements) {
      for (final building in settlement.buildings) {
        total += BuildingCatalog.researchCapacityOf(building);
      }
    }
    return total;
  }

  /// Number of buildings across [settlements].
  static int buildingCountOf(Iterable<Settlement> settlements) {
    var total = 0;
    for (final settlement in settlements) {
      total += settlement.buildingCount;
    }
    return total;
  }

  /// Sum of building development levels across [settlements].
  static int buildingLevelsOf(Iterable<Settlement> settlements) {
    var total = 0;
    for (final settlement in settlements) {
      total += settlement.buildingLevels;
    }
    return total;
  }

  /// Catalog asset value of all buildings in [settlements].
  static int assetValueOf(Iterable<Settlement> settlements) {
    var total = 0;
    for (final settlement in settlements) {
      for (final building in settlement.buildings) {
        total += BuildingCatalog.investedValue(building);
      }
    }
    return total;
  }
}
