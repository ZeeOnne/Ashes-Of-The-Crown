import '../../../core/localization/app_strings.dart';
import '../../../game_engine/game_engine.dart';

/// Presentation helpers that format engine values for display.
///
/// These helpers never decide game rules: whether an action is allowed always
/// comes from `BuildingActionAssessment` in the engine.
List<({ResourceType type, int amount})> resourceEntries(
  ResourceInventory inventory,
) {
  return [
    for (final type in ResourceType.values)
      if (inventory[type] > 0) (type: type, amount: inventory[type]),
  ];
}

/// Formats the non-zero resources of [inventory], for example
/// `30 Crown, 20 Timber, 10 Stone`.
String formatResourceList(
  ResourceInventory inventory, {
  String zeroLabel = 'None',
}) {
  final entries = resourceEntries(inventory);
  if (entries.isEmpty) return zeroLabel;
  return entries
      .map((entry) => '${entry.amount} ${entry.type.displayName}')
      .join(', ');
}

/// Formats a signed change without the resource name, for example `+6`,
/// `−2`, or `0`.
String formatSigned(int amount) {
  if (amount == 0) return '0';
  return amount > 0 ? '+$amount' : '−${amount.abs()}';
}

/// Formats a signed change such as `+6 Grain` or `−2 Crown`.
String formatSignedAmount(ResourceType type, int amount) {
  if (amount == 0) return '0 ${type.displayName}';
  return '${formatSigned(amount)} ${type.displayName}';
}

/// Net change of one resource per economic cycle as currently configured:
/// production plus market income minus maintenance.
int netPerCycle(DomainEconomy economy, ResourceType type) {
  final income = type == ResourceType.crown ? economy.marketIncome : 0;
  return economy.production[type] + income - economy.maintenance[type];
}

/// Treasury after one economic cycle if nothing else changes and no
/// liquidation occurs.
int projectedTreasury(PlayerDomain domain) =>
    domain.treasury + netPerCycle(domain.economy, ResourceType.crown);

/// Detailed effect lines for one building level, used in inspections and
/// confirmation dialogs.
List<String> levelEffectLines(BuildingLevelDefinition level) {
  final lines = <String>[];
  for (final entry in resourceEntries(level.production)) {
    lines.add('+${entry.amount} ${entry.type.displayName} produced per cycle');
  }
  if (level.marketIncome > 0) {
    lines.add('+${level.marketIncome} Crown market income per cycle');
  }
  final maintenance = resourceEntries(level.maintenance);
  if (maintenance.isNotEmpty) {
    lines.add(
      'Upkeep: ${maintenance.map((entry) => '${entry.amount} ${entry.type.displayName}').join(', ')} per cycle',
    );
  } else {
    lines.add('No upkeep');
  }
  if (level.defence > 0) {
    lines.add('${level.defence} Defence');
  }
  if (level.researchCapacity > 0) {
    lines.add('${level.researchCapacity} Research capacity');
  }
  return lines;
}

/// Compact one-line effect summary for cards, for example
/// `+6 Grain  ·  Upkeep 2 Crown`.
String levelEffectSummary(BuildingLevelDefinition level) {
  final parts = <String>[];
  for (final entry in resourceEntries(level.production)) {
    parts.add('+${entry.amount} ${entry.type.displayName}');
  }
  if (level.marketIncome > 0) {
    parts.add('+${level.marketIncome} Crown income');
  }
  if (level.defence > 0) {
    parts.add('${level.defence} Defence');
  }
  if (level.researchCapacity > 0) {
    parts.add('${level.researchCapacity} Research');
  }
  final maintenance = resourceEntries(level.maintenance);
  if (maintenance.isNotEmpty) {
    parts.add(
      'Upkeep ${maintenance.map((entry) => '${entry.amount} ${entry.type.displayName}').join(', ')}',
    );
  }
  return parts.join('  ·  ');
}

/// Text listing every prerequisite in [requirements], for the development
/// path table. Live status comes from `RequirementEvaluation` instead.
String formatRequirementSummary(BuildingRequirements requirements) {
  final parts = <String>[];
  if (requirements.minimumDevelopmentLevel > 1) {
    parts.add('Development level ${requirements.minimumDevelopmentLevel}');
  }
  final requiredBuilding = requirements.requiredBuilding;
  if (requiredBuilding != null) {
    parts.add(
      '${BuildingCatalog.byType(requiredBuilding).name} level '
      '${requirements.requiredBuildingLevel}',
    );
  }
  final terrain = requirements.requiredTerrain;
  if (terrain != null) {
    parts.add('${terrain.displayName} terrain');
  }
  return parts.isEmpty ? AppStrings.dialogRequirementNone : parts.join(' · ');
}

/// Full requirement line, for example
/// `Settlement development level 3 (current 2)`.
String formatRequirement(RequirementEvaluation evaluation) =>
    '${evaluation.label} (${evaluation.current})';

String _lowerFirst(String text) {
  if (text.isEmpty) return text;
  return text[0].toLowerCase() + text.substring(1);
}

/// Short explanation of why an assessed action is blocked, or `null` when the
/// engine allows it.
String? blockedReason(BuildingActionAssessment assessment) {
  if (assessment.isAllowed) return null;
  switch (assessment.blockingError!) {
    case ConstructionError.requirementsNotMet:
      final missing = assessment.requirementEvaluations
          .where((evaluation) => !evaluation.satisfied)
          .map(
            (evaluation) =>
                '${_lowerFirst(evaluation.label)} (${evaluation.current})',
          )
          .join('; ');
      return 'Requires $missing';
    case ConstructionError.insufficientResources:
      return 'Not enough resources: short ${formatResourceList(assessment.shortfall)}';
    case ConstructionError.maximumLevelReached:
      return 'Maximum development level reached';
    case ConstructionError.buildingAlreadyExists:
      return 'Already built here';
    case ConstructionError.buildingNotFound:
      return 'Not built here';
    case ConstructionError.unknownPlayer:
    case ConstructionError.unknownSettlement:
    case ConstructionError.settlementNotOwned:
      return 'Unavailable';
  }
}
