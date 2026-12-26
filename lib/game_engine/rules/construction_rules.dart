import '../buildings/building.dart';
import '../buildings/building_catalog.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../game/territory.dart';
import '../resources/resource_inventory.dart';
import '../settlements/settlement.dart';
import '../world/region.dart';

/// Reasons a building construction or upgrade action can be rejected.
enum ConstructionError {
  unknownPlayer,
  unknownSettlement,
  settlementNotOwned,
  buildingAlreadyExists,
  buildingNotFound,
  maximumLevelReached,
  requirementsNotMet,
  insufficientResources,
}

/// Thrown when a construction or upgrade is invalid.
class ConstructionException implements Exception {
  const ConstructionException(this.error, this.message, {this.shortfall});

  final ConstructionError error;
  final String message;

  /// Missing resources when [error] is
  /// [ConstructionError.insufficientResources].
  final ResourceInventory? shortfall;

  @override
  String toString() => 'ConstructionException(${error.name}): $message';
}

/// Whether a building action would construct a new building or upgrade one.
enum ConstructionActionKind { construct, upgrade }

/// One prerequisite of a building level with its status in a settlement.
class RequirementEvaluation {
  const RequirementEvaluation({
    required this.label,
    required this.current,
    required this.satisfied,
  });

  /// What is required, for example `Settlement development level 3`.
  final String label;

  /// The settlement's current value, for example `current 2`.
  final String current;

  final bool satisfied;
}

/// Result of checking whether one construction or upgrade action is legal.
///
/// Produced by [ConstructionRules.assessConstruction] and
/// [ConstructionRules.assessUpgrade]. UI code renders these facts and never
/// re-implements the rules: an action is allowed exactly when [isAllowed] is
/// true, and the action itself repeats the same validation.
class BuildingActionAssessment {
  BuildingActionAssessment({
    required this.kind,
    required this.type,
    required this.requirements,
    required List<RequirementEvaluation> requirementEvaluations,
    required this.cost,
    required this.shortfall,
    required this.targetLevel,
    required this.targetLevelData,
    required this.blockingError,
    required this.blockingMessage,
  }) : requirementEvaluations = List.unmodifiable(requirementEvaluations);

  final ConstructionActionKind kind;
  final BuildingType type;

  /// The prerequisites for the target level. Empty when the action is not
  /// applicable.
  final BuildingRequirements requirements;

  /// Every catalog prerequisite with its status in the target settlement.
  final List<RequirementEvaluation> requirementEvaluations;

  /// Catalog cost of the action; zero when the action is not applicable.
  final ResourceInventory cost;

  /// Resources missing to pay [cost]; zero when affordable.
  final ResourceInventory shortfall;

  /// Level the building would have after the action, or `null` when the
  /// action is not applicable (unknown target, already built, maximum level).
  final int? targetLevel;

  /// Catalog data for [targetLevel], or `null` when not applicable.
  final BuildingLevelDefinition? targetLevelData;

  /// The first rule that blocks the action, or `null` when it is allowed.
  final ConstructionError? blockingError;

  /// Human-readable explanation of [blockingError].
  final String? blockingMessage;

  /// Whether the engine rules allow the action as-is.
  bool get isAllowed => blockingError == null;

  bool get isAffordable => shortfall.totalUnits == 0;

  bool get requirementsMet =>
      requirementEvaluations.every((evaluation) => evaluation.satisfied);

  @override
  String toString() =>
      'BuildingActionAssessment(${kind.name} ${type.name}, '
      'targetLevel: $targetLevel, allowed: $isAllowed, '
      'blockingError: ${blockingError?.name})';
}

/// Validated, immutable construction and upgrade actions.
///
/// Costs, development levels, production, maintenance, and requirements all
/// come from [BuildingCatalog]. Failures leave the original state untouched.
class ConstructionRules {
  const ConstructionRules._();

  /// Constructs a level-1 [type] building in [settlementId] for [playerId].
  ///
  /// Validates player existence, settlement existence, ownership,
  /// absence of the building, catalog requirements, and affordability before
  /// returning a new state with the cost deducted.
  static GameState constructBuilding(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    final assessment = assessConstruction(
      state,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
    if (!assessment.isAllowed) {
      throw _exceptionFor(assessment);
    }
    final target = _resolveTarget(
      state,
      playerId: playerId,
      settlementId: settlementId,
    );
    final levelData = assessment.targetLevelData!;
    final updatedSettlement = target.settlement.withBuildings([
      ...target.settlement.buildings,
      Building(type: type, level: 1),
    ]);
    return _apply(
      state: state,
      target: target,
      updatedSettlement: updatedSettlement,
      updatedResources: target.player.resources.subtract(levelData.cost),
    );
  }

  /// Upgrades the existing [type] building in [settlementId] by one level.
  ///
  /// Validates player, settlement, ownership, presence of the building,
  /// maximum level, next-level requirements, and affordability before
  /// returning a new state with the upgrade cost deducted.
  static GameState upgradeBuilding(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    final assessment = assessUpgrade(
      state,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
    if (!assessment.isAllowed) {
      throw _exceptionFor(assessment);
    }
    final target = _resolveTarget(
      state,
      playerId: playerId,
      settlementId: settlementId,
    );
    final levelData = assessment.targetLevelData!;
    final nextLevel = assessment.targetLevel!;
    final updatedBuildings = [
      for (final building in target.settlement.buildings)
        if (building.type == type)
          Building(type: type, level: nextLevel)
        else
          building,
    ];
    final updatedSettlement = target.settlement.withBuildings(updatedBuildings);
    return _apply(
      state: state,
      target: target,
      updatedSettlement: updatedSettlement,
      updatedResources: target.player.resources.subtract(levelData.cost),
    );
  }

  /// Checks whether [playerId] may construct a level-1 [type] in
  /// [settlementId], without changing any state.
  ///
  /// Never throws for game-rule reasons; inspect [BuildingActionAssessment]
  /// for the blocking error, cost, shortfall, and requirement status.
  static BuildingActionAssessment assessConstruction(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    return _assess(
      state,
      kind: ConstructionActionKind.construct,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
  }

  /// Checks whether [playerId] may upgrade the existing [type] building in
  /// [settlementId] by one level, without changing any state.
  ///
  /// Never throws for game-rule reasons; inspect [BuildingActionAssessment]
  /// for the blocking error, cost, shortfall, and requirement status.
  static BuildingActionAssessment assessUpgrade(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    return _assess(
      state,
      kind: ConstructionActionKind.upgrade,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
  }

  static BuildingActionAssessment _assess(
    GameState state, {
    required ConstructionActionKind kind,
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    BuildingActionAssessment blocked(ConstructionError error, String message) {
      return BuildingActionAssessment(
        kind: kind,
        type: type,
        requirements: const BuildingRequirements(),
        requirementEvaluations: const [],
        cost: ResourceInventory.zero(),
        shortfall: ResourceInventory.zero(),
        targetLevel: null,
        targetLevelData: null,
        blockingError: error,
        blockingMessage: message,
      );
    }

    final player = state.playerById(playerId);
    if (player == null) {
      return blocked(
        ConstructionError.unknownPlayer,
        'Player "$playerId" does not exist.',
      );
    }
    final settlement = state.settlementById(settlementId);
    if (settlement == null) {
      return blocked(
        ConstructionError.unknownSettlement,
        'Settlement "$settlementId" does not exist.',
      );
    }
    final territory = state.territoryOf(settlement.regionId);
    if (territory.ownerId != playerId) {
      return blocked(
        ConstructionError.settlementNotOwned,
        'Settlement "$settlementId" in ${territory.regionId.displayName} is '
        'not owned by player "$playerId".',
      );
    }

    final definition = BuildingCatalog.byType(type);
    final existing = settlement.buildingOf(type);
    final int targetLevel;
    if (kind == ConstructionActionKind.construct) {
      if (existing != null) {
        return blocked(
          ConstructionError.buildingAlreadyExists,
          '${type.displayName} already exists in settlement "$settlementId".',
        );
      }
      targetLevel = 1;
    } else {
      if (existing == null) {
        return blocked(
          ConstructionError.buildingNotFound,
          '${type.displayName} is not built in settlement "$settlementId".',
        );
      }
      if (existing.level >= definition.maxLevel) {
        return blocked(
          ConstructionError.maximumLevelReached,
          '${type.displayName} in "$settlementId" is already at maximum level '
          '${definition.maxLevel}.',
        );
      }
      targetLevel = existing.level + 1;
    }

    final levelData = definition.levelDefinition(targetLevel);
    final region = state.world.regionById(territory.regionId);
    final evaluations = _requirementEvaluations(
      settlement: settlement,
      region: region,
      requirements: levelData.requirements,
    );
    final failures = _requirementFailures(
      settlement: settlement,
      region: region,
      requirements: levelData.requirements,
    );
    final shortfall = player.resources.shortfall(levelData.cost);

    ConstructionError? error;
    String? message;
    if (failures.isNotEmpty) {
      error = ConstructionError.requirementsNotMet;
      message = _requirementsMessage(type, settlement.id, failures);
    } else if (shortfall.totalUnits > 0) {
      error = ConstructionError.insufficientResources;
      message = _unaffordableMessage(
        player: player,
        kind: kind,
        type: type,
        settlementId: settlementId,
        targetLevel: targetLevel,
        shortfall: shortfall,
      );
    }

    return BuildingActionAssessment(
      kind: kind,
      type: type,
      requirements: levelData.requirements,
      requirementEvaluations: evaluations,
      cost: levelData.cost,
      shortfall: shortfall,
      targetLevel: targetLevel,
      targetLevelData: levelData,
      blockingError: error,
      blockingMessage: message,
    );
  }

  static ConstructionException _exceptionFor(
    BuildingActionAssessment assessment,
  ) {
    return ConstructionException(
      assessment.blockingError!,
      assessment.blockingMessage!,
      shortfall:
          assessment.blockingError == ConstructionError.insufficientResources
          ? assessment.shortfall
          : null,
    );
  }

  static _ResolvedTarget _resolveTarget(
    GameState state, {
    required String playerId,
    required String settlementId,
  }) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw ConstructionException(
        ConstructionError.unknownPlayer,
        'Player "$playerId" does not exist.',
      );
    }
    final settlement = state.settlementById(settlementId);
    if (settlement == null) {
      throw ConstructionException(
        ConstructionError.unknownSettlement,
        'Settlement "$settlementId" does not exist.',
      );
    }
    final territory = state.territoryOf(settlement.regionId);
    if (territory.ownerId != playerId) {
      throw ConstructionException(
        ConstructionError.settlementNotOwned,
        'Settlement "$settlementId" in ${territory.regionId.displayName} is '
        'not owned by player "$playerId".',
      );
    }
    return _ResolvedTarget(
      player: player,
      territory: territory,
      settlement: settlement,
    );
  }

  static List<RequirementEvaluation> _requirementEvaluations({
    required Settlement settlement,
    required Region region,
    required BuildingRequirements requirements,
  }) {
    final evaluations = <RequirementEvaluation>[];
    final minimum = requirements.minimumDevelopmentLevel;
    if (minimum > 1 || settlement.developmentLevel < minimum) {
      evaluations.add(
        RequirementEvaluation(
          label: 'Settlement development level $minimum',
          current: 'current ${settlement.developmentLevel}',
          satisfied: settlement.developmentLevel >= minimum,
        ),
      );
    }

    final requiredTerrain = requirements.requiredTerrain;
    if (requiredTerrain != null) {
      evaluations.add(
        RequirementEvaluation(
          label: '${requiredTerrain.displayName} terrain',
          current: 'current ${region.terrain.displayName}',
          satisfied: region.terrain == requiredTerrain,
        ),
      );
    }

    final requiredBuilding = requirements.requiredBuilding;
    if (requiredBuilding != null) {
      final presentLevel = settlement.levelOf(requiredBuilding);
      evaluations.add(
        RequirementEvaluation(
          label:
              '${requiredBuilding.displayName} level '
              '${requirements.requiredBuildingLevel}',
          current: presentLevel == 0
              ? 'current not built'
              : 'current level $presentLevel',
          satisfied: presentLevel >= requirements.requiredBuildingLevel,
        ),
      );
    }
    return evaluations;
  }

  static List<String> _requirementFailures({
    required Settlement settlement,
    required Region region,
    required BuildingRequirements requirements,
  }) {
    final failures = <String>[];
    if (settlement.developmentLevel < requirements.minimumDevelopmentLevel) {
      failures.add(
        'settlement development level ${settlement.developmentLevel} is below '
        'the required ${requirements.minimumDevelopmentLevel}',
      );
    }

    final requiredTerrain = requirements.requiredTerrain;
    if (requiredTerrain != null && region.terrain != requiredTerrain) {
      failures.add(
        'requires ${requiredTerrain.displayName} terrain, but '
        '${region.name} is ${region.terrain.displayName}',
      );
    }

    final requiredBuilding = requirements.requiredBuilding;
    if (requiredBuilding != null) {
      final presentLevel = settlement.levelOf(requiredBuilding);
      if (presentLevel < requirements.requiredBuildingLevel) {
        failures.add(
          'requires ${requiredBuilding.displayName} level '
          '${requirements.requiredBuildingLevel} (present: $presentLevel)',
        );
      }
    }
    return failures;
  }

  static String _requirementsMessage(
    BuildingType type,
    String settlementId,
    List<String> failures,
  ) {
    return 'Cannot build ${type.displayName} in settlement '
        '"$settlementId": ${failures.join('; ')}.';
  }

  static String _unaffordableMessage({
    required PlayerState player,
    required ConstructionActionKind kind,
    required BuildingType type,
    required String settlementId,
    required int targetLevel,
    required ResourceInventory shortfall,
  }) {
    final action = kind == ConstructionActionKind.construct
        ? 'construct ${type.displayName} in "$settlementId"'
        : 'upgrade ${type.displayName} to level $targetLevel in '
              '"$settlementId"';
    return 'Player "${player.id}" cannot afford to $action; '
        'missing $shortfall.';
  }

  static GameState _apply({
    required GameState state,
    required _ResolvedTarget target,
    required Settlement updatedSettlement,
    required ResourceInventory updatedResources,
  }) {
    final updatedTerritories = [
      for (final territory in state.territories)
        if (territory.regionId == target.territory.regionId)
          territory.withSettlement(updatedSettlement)
        else
          territory,
    ];
    final updatedPlayers = [
      for (final player in state.players)
        if (player.id == target.player.id)
          player.copyWith(resources: updatedResources)
        else
          player,
    ];
    return state.copyWith(
      players: updatedPlayers,
      territories: updatedTerritories,
    );
  }
}

class _ResolvedTarget {
  const _ResolvedTarget({
    required this.player,
    required this.territory,
    required this.settlement,
  });

  final PlayerState player;
  final Territory territory;
  final Settlement settlement;
}
