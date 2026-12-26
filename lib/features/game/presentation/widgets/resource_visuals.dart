import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';

/// Icon for a resource in lists, ledgers, and dialogs.
IconData resourceIcon(ResourceType type) {
  switch (type) {
    case ResourceType.crown:
      return Icons.payments_rounded;
    case ResourceType.grain:
      return Icons.grain_rounded;
    case ResourceType.timber:
      return Icons.park_rounded;
    case ResourceType.iron:
      return Icons.hardware_rounded;
    case ResourceType.stone:
      return Icons.terrain_rounded;
    case ResourceType.luxuryGoods:
      return Icons.diamond_rounded;
    case ResourceType.influence:
      return Icons.campaign_rounded;
  }
}

/// Muted accent colour for a resource.
Color resourceColor(ResourceType type) {
  switch (type) {
    case ResourceType.crown:
      return AppColors.goldBright;
    case ResourceType.grain:
      return AppColors.sage;
    case ResourceType.timber:
      return const Color(0xFFC39B72);
    case ResourceType.iron:
      return AppColors.steel;
    case ResourceType.stone:
      return AppColors.parchmentMuted;
    case ResourceType.luxuryGoods:
      return const Color(0xFFD8A8C8);
    case ResourceType.influence:
      return const Color(0xFFB7A6E0);
  }
}

/// Icon for a region's dominant terrain.
IconData terrainIcon(TerrainType terrain) {
  switch (terrain) {
    case TerrainType.heartland:
      return Icons.account_balance_rounded;
    case TerrainType.plains:
      return Icons.grass_rounded;
    case TerrainType.mountains:
      return Icons.terrain_rounded;
    case TerrainType.coast:
      return Icons.waves_rounded;
    case TerrainType.forest:
      return Icons.forest_rounded;
    case TerrainType.marches:
      return Icons.landscape_rounded;
    case TerrainType.highlands:
      return Icons.filter_hdr_rounded;
    case TerrainType.valley:
      return Icons.nature_rounded;
  }
}

/// Small bordered chip showing an amount of one resource.
class ResourceChip extends StatelessWidget {
  const ResourceChip({
    super.key,
    required this.type,
    required this.amount,
    this.prefix = '',
  });

  final ResourceType type;
  final int amount;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final color = resourceColor(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(resourceIcon(type), size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            '$prefix$amount ${type.displayName}',
            style: AppTextStyles.body(
              size: 12.5,
              height: 1.2,
              color: AppColors.parchment,
            ),
          ),
        ],
      ),
    );
  }
}
