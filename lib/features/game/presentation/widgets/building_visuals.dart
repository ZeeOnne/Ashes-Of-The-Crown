import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../game_engine/game_engine.dart';

/// Icon shown for a building type.
IconData buildingIcon(BuildingType type) {
  switch (type) {
    case BuildingType.farm:
      return Icons.grass_rounded;
    case BuildingType.lumberCamp:
      return Icons.park_rounded;
    case BuildingType.ironMine:
      return Icons.construction_rounded;
    case BuildingType.quarry:
      return Icons.terrain_rounded;
    case BuildingType.market:
      return Icons.storefront_rounded;
    case BuildingType.port:
      return Icons.anchor_rounded;
    case BuildingType.fortress:
      return Icons.shield_rounded;
    case BuildingType.university:
      return Icons.school_rounded;
  }
}

/// Accent colour for a building role, drawn from the existing palette.
Color roleColor(BuildingRole role) {
  switch (role) {
    case BuildingRole.production:
      return AppColors.sage;
    case BuildingRole.commerce:
      return AppColors.gold;
    case BuildingRole.defence:
      return AppColors.emberBright;
    case BuildingRole.research:
      return AppColors.steel;
  }
}

/// Framed role icon used on building cards and in the ledger dialog.
class BuildingIconBadge extends StatelessWidget {
  const BuildingIconBadge({super.key, required this.type, this.size = 42});

  final BuildingType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final role = BuildingCatalog.byType(type).role;
    final accent = roleColor(role);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.16),
            AppColors.ink.withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Icon(buildingIcon(type), color: accent, size: size * 0.5),
    );
  }
}

/// Row of small diamonds showing a building's development level out of three.
class LevelPips extends StatelessWidget {
  const LevelPips({super.key, required this.level, required this.maxLevel});

  final int level;
  final int maxLevel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Level $level of $maxLevel',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= maxLevel; i++)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Transform.rotate(
                  angle: 0.785398,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i <= level
                          ? AppColors.gold
                          : AppColors.ink.withValues(alpha: 0.6),
                      border: Border.all(
                        color: i <= level
                            ? AppColors.goldBright
                            : AppColors.goldDeep,
                        width: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
