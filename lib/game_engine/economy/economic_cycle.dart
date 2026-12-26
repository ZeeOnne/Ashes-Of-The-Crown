import '../buildings/building.dart';
import '../buildings/building_catalog.dart';
import '../economy/domain_economy.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../game/territory.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../settlements/settlement.dart';

/// Thrown when a player cannot pay maintenance after production is added.
class EconomicCycleException implements Exception {
  const EconomicCycleException({
    required this.playerId,
    required this.shortfall,
  });

  /// The player whose domain could not pay maintenance.
  final String playerId;

  /// Amount missing for each resource that could not be covered.
  final ResourceInventory shortfall;

  @override
  String toString() =>
      'EconomicCycleException: player "$playerId" cannot pay maintenance; '
      'shortfall $shortfall';
}

/// A building seized and sold to cover an unpayable maintenance bill.
///
/// Emergency liquidation is the deterministic consequence of a maintenance
/// crisis in [EconomicCycle.resolve]: the building is removed from its
/// settlement and half of its cumulative catalog value (rounded down) is
/// credited to the owner's treasury as Crowns.
class BuildingLiquidation {
  const BuildingLiquidation({
    required this.settlementId,
    required this.buildingType,
    required this.buildingLevel,
    required this.proceeds,
  });

  final String settlementId;
  final BuildingType buildingType;

  /// The level the building had when it was liquidated.
  final int buildingLevel;

  /// Crowns credited to the owner's treasury for the seized building.
  final int proceeds;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BuildingLiquidation &&
        other.settlementId == settlementId &&
        other.buildingType == buildingType &&
        other.buildingLevel == buildingLevel &&
        other.proceeds == proceeds;
  }

  @override
  int get hashCode =>
      Object.hash(settlementId, buildingType, buildingLevel, proceeds);

  @override
  String toString() =>
      'BuildingLiquidation(${buildingType.name} L$buildingLevel in '
      '$settlementId for $proceeds CR)';
}

/// The deterministic economic outcome for one player for one cycle.
class EconomicCycleReport {
  EconomicCycleReport({
    required this.playerId,
    required this.production,
    required this.maintenance,
    required this.marketIncome,
    required this.resourcesBefore,
    required this.resourcesAfter,
    ResourceInventory? maintenanceShortfall,
    List<BuildingLiquidation> liquidations = const [],
  }) : maintenanceShortfall = maintenanceShortfall ?? ResourceInventory.zero(),
       liquidations = List.unmodifiable(liquidations);

  final String playerId;

  /// Resources added from building production.
  final ResourceInventory production;

  /// Resources deducted as building maintenance.
  final ResourceInventory maintenance;

  /// Crowns added as commercial income from Markets and Ports.
  final int marketIncome;

  final ResourceInventory resourcesBefore;
  final ResourceInventory resourcesAfter;

  /// The upkeep the player could not cover from the first calculation of the
  /// cycle, before any emergency liquidation. All zero when upkeep was paid
  /// without a crisis.
  final ResourceInventory maintenanceShortfall;

  /// Buildings seized and sold to cover [maintenanceShortfall], in the order
  /// they were liquidated. Empty when upkeep was paid without a crisis.
  final List<BuildingLiquidation> liquidations;

  /// Whether the player could not pay upkeep and had buildings liquidated.
  bool get hadMaintenanceCrisis => liquidations.isNotEmpty;

  /// Total Crowns credited from emergency liquidation.
  int get liquidationProceeds {
    var total = 0;
    for (final liquidation in liquidations) {
      total += liquidation.proceeds;
    }
    return total;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EconomicCycleReport &&
        other.playerId == playerId &&
        other.production == production &&
        other.maintenance == maintenance &&
        other.marketIncome == marketIncome &&
        other.resourcesBefore == resourcesBefore &&
        other.resourcesAfter == resourcesAfter &&
        other.maintenanceShortfall == maintenanceShortfall &&
        listEquals(other.liquidations, liquidations);
  }

  @override
  int get hashCode => Object.hash(
    playerId,
    production,
    maintenance,
    marketIncome,
    resourcesBefore,
    resourcesAfter,
    maintenanceShortfall,
    Object.hashAll(liquidations),
  );

  @override
  String toString() =>
      'EconomicCycleReport($playerId, +$production, -$maintenance, '
      '+$marketIncome CR)';
}

/// Result of resolving one economic cycle: the new state and per-player
/// reports in turn order.
class EconomicCycleResult {
  EconomicCycleResult({
    required this.state,
    required List<EconomicCycleReport> reports,
  }) : reports = List.unmodifiable(reports);

  final GameState state;
  final List<EconomicCycleReport> reports;

  /// Returns the report for [playerId].
  ///
  /// Throws [ArgumentError] when no report exists for that player.
  EconomicCycleReport reportFor(String playerId) {
    for (final report in reports) {
      if (report.playerId == playerId) return report;
    }
    throw ArgumentError.value(playerId, 'playerId', 'No report for player.');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EconomicCycleResult) return false;
    if (other.state != state || other.reports.length != reports.length) {
      return false;
    }
    for (var i = 0; i < reports.length; i++) {
      if (other.reports[i] != reports[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(state, Object.hashAll(reports));

  @override
  String toString() =>
      'EconomicCycleResult(players: ${reports.length}, state: $state)';
}

/// Deterministic basic economic cycle for every player, in turn order.
///
/// [EconomicCycle.run] processes each player in turn order:
/// 1. calculate building production and market income from owned settlements;
/// 2. add produced resources to the player's inventory;
/// 3. validate and deduct maintenance, throwing [EconomicCycleException] if
///    the player cannot pay after production (the original state is left
///    untouched and no player is partially updated);
/// 4. add Crown market income from Markets and Ports;
/// 5. commit non-negative inventories into a new immutable state.
///
/// [EconomicCycle.resolve] follows the same order but handles a maintenance
/// shortfall deterministically instead of failing: buildings are liquidated
/// one at a time for Crowns until the reduced upkeep is affordable, and every
/// liquidation is reported. No resources are ever discarded silently and
/// inventories never become negative.
///
/// No randomness, faction doctrine, difficulty modifier, or region yield is
/// applied. Every calculation is integer and deterministic.
class EconomicCycle {
  const EconomicCycle._();

  /// Runs the economic cycle and throws [EconomicCycleException] when a
  /// player cannot pay maintenance after production is added.
  static EconomicCycleResult run(GameState state) {
    final updatedPlayers = <PlayerState>[];
    final reports = <EconomicCycleReport>[];

    for (final player in state.players) {
      final settlements = state.settlementsOwnedBy(player.id);
      final economy = EconomyCalculator.summarize(settlements);
      final before = player.resources;

      // 2. Add produced resources.
      var after = before.add(economy.production);

      // 3. Validate and deduct maintenance.
      if (!after.canAfford(economy.maintenance)) {
        throw EconomicCycleException(
          playerId: player.id,
          shortfall: after.shortfall(economy.maintenance),
        );
      }
      after = after.subtract(economy.maintenance);

      // 4. Apply market income where applicable.
      if (economy.marketIncome > 0) {
        after = after.add(_crowns(economy.marketIncome));
      }

      // 5. ResourceInventory guarantees every amount is non-negative.
      updatedPlayers.add(player.copyWith(resources: after));
      reports.add(
        EconomicCycleReport(
          playerId: player.id,
          production: economy.production,
          maintenance: economy.maintenance,
          marketIncome: economy.marketIncome,
          resourcesBefore: before,
          resourcesAfter: after,
        ),
      );
    }

    return EconomicCycleResult(
      state: state.copyWith(players: updatedPlayers),
      reports: reports,
    );
  }

  /// Runs the economic cycle for every player in turn order and resolves
  /// maintenance shortfalls by emergency liquidation.
  ///
  /// For a solvent player the outcome is identical to [run]. When a player
  /// cannot cover maintenance after production is added:
  /// 1. the shortfall is recorded in [EconomicCycleReport.maintenanceShortfall];
  /// 2. the building with the highest maintenance is liquidated (ties broken
  ///    by invested catalog value, then canonical settlement and building
  ///    order) and half of its cumulative catalog value, rounded down, is
  ///    credited to the treasury as Crowns;
  /// 3. production, maintenance, and market income are recalculated for the
  ///    remaining buildings and the check repeats until upkeep is affordable;
  /// 4. every liquidation is recorded in [EconomicCycleReport.liquidations].
  ///
  /// The domain is recomputed from the final standing buildings, so the
  /// report always balances: before + production + liquidation proceeds -
  /// maintenance + market income = after. Inventories never become negative.
  static EconomicCycleResult resolve(GameState state) {
    var territories = List<Territory>.of(state.territories);
    final updatedPlayers = <PlayerState>[];
    final reports = <EconomicCycleReport>[];

    for (final player in state.players) {
      final before = player.resources;
      final liquidations = <BuildingLiquidation>[];
      var shortfall = ResourceInventory.zero();
      var hadShortfall = false;

      DomainEconomy economy;
      ResourceInventory after;
      while (true) {
        economy = _summarizeOwned(territories, player.id);
        after = before.add(economy.production);
        final proceeds = _proceedsOf(liquidations);
        if (proceeds > 0) {
          after = after.add(_crowns(proceeds));
        }
        if (after.canAfford(economy.maintenance)) break;
        if (!hadShortfall) {
          shortfall = after.shortfall(economy.maintenance);
          hadShortfall = true;
        }
        final candidate = _pickLiquidationCandidate(
          territories: territories,
          playerId: player.id,
        );
        if (candidate == null) {
          // No building has maintenance left to cut, so the shortfall cannot
          // be resolved by liquidation.
          throw EconomicCycleException(
            playerId: player.id,
            shortfall: after.shortfall(economy.maintenance),
          );
        }
        territories = candidate.removeFrom(territories);
        liquidations.add(
          BuildingLiquidation(
            settlementId: candidate.settlement.id,
            buildingType: candidate.building.type,
            buildingLevel: candidate.building.level,
            proceeds: candidate.proceeds,
          ),
        );
      }

      after = after.subtract(economy.maintenance);
      if (economy.marketIncome > 0) {
        after = after.add(_crowns(economy.marketIncome));
      }

      updatedPlayers.add(player.copyWith(resources: after));
      reports.add(
        EconomicCycleReport(
          playerId: player.id,
          production: economy.production,
          maintenance: economy.maintenance,
          marketIncome: economy.marketIncome,
          resourcesBefore: before,
          resourcesAfter: after,
          maintenanceShortfall: shortfall,
          liquidations: liquidations,
        ),
      );
    }

    return EconomicCycleResult(
      state: state.copyWith(players: updatedPlayers, territories: territories),
      reports: reports,
    );
  }

  /// Convenience wrapper returning only the updated immutable state.
  static GameState advance(GameState state) => run(state).state;

  static ResourceInventory _crowns(int amount) {
    return ResourceInventory.fromMap({
      for (final type in ResourceType.values)
        type: type == ResourceType.crown ? amount : 0,
    });
  }

  static int _proceedsOf(List<BuildingLiquidation> liquidations) => liquidations
      .fold(0, (total, liquidation) => total + liquidation.proceeds);

  static DomainEconomy _summarizeOwned(
    List<Territory> territories,
    String playerId,
  ) {
    final settlements = <Settlement>[
      for (final territory in territories)
        if (territory.ownerId == playerId) ...territory.settlements,
    ];
    return EconomyCalculator.summarize(settlements);
  }

  static _LiquidationCandidate? _pickLiquidationCandidate({
    required List<Territory> territories,
    required String playerId,
  }) {
    _LiquidationCandidate? best;
    for (final territory in territories) {
      if (territory.ownerId != playerId) continue;
      for (final settlement in territory.settlements) {
        for (final building in settlement.buildings) {
          final maintenanceUnits = BuildingCatalog.maintenanceOf(building)
              .totalUnits;
          if (maintenanceUnits == 0) continue;
          final candidate = _LiquidationCandidate(
            territory: territory,
            settlement: settlement,
            building: building,
            maintenanceUnits: maintenanceUnits,
            proceeds: BuildingCatalog.investedValue(building) ~/ 2,
          );
          if (best == null ||
              candidate.maintenanceUnits > best.maintenanceUnits ||
              (candidate.maintenanceUnits == best.maintenanceUnits &&
                  candidate.investedValue > best.investedValue)) {
            best = candidate;
          }
        }
      }
    }
    return best;
  }
}

class _LiquidationCandidate {
  _LiquidationCandidate({
    required this.territory,
    required this.settlement,
    required this.building,
    required this.maintenanceUnits,
    required this.proceeds,
  });

  final Territory territory;
  final Settlement settlement;
  final Building building;
  final int maintenanceUnits;
  final int proceeds;

  int get investedValue => BuildingCatalog.investedValue(building);

  /// Returns a territory list with [building] removed from its settlement.
  List<Territory> removeFrom(List<Territory> territories) {
    final updatedSettlement = settlement.withBuildings([
      for (final other in settlement.buildings)
        if (other.type != building.type) other,
    ]);
    return [
      for (final current in territories)
        if (current.regionId == territory.regionId)
          current.withSettlement(updatedSettlement)
        else
          current,
    ];
  }
}
