import '../buildings/building.dart';
import '../buildings/building_catalog.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';

/// Creates the shared, faction-independent starting settlement for a player.
///
/// Every player receives the same level-1 Farm in their assigned region, so
/// starting settlement value and early production are identical across
/// factions and regions. Regional yields and terrain remain opportunities
/// for later choices rather than free starting wealth.
class StartingDomain {
  const StartingDomain._();

  /// The building every starting settlement receives.
  static final Building startingBuilding = Building(
    type: BuildingType.farm,
    level: 1,
  );

  /// Builds the starting settlement for [playerId] in [regionId].
  static Settlement createSettlement({
    required String playerId,
    required RegionId regionId,
  }) {
    return Settlement(
      id: '$playerId-seat',
      name: '${regionId.displayName} Seat',
      regionId: regionId,
      buildings: [startingBuilding],
    );
  }

  /// Catalog asset value of the shared starting settlement.
  static int get economicValue =>
      BuildingCatalog.investedValue(startingBuilding);
}
