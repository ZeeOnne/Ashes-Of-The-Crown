import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import 'resource_visuals.dart';

/// Treasury and resource strip for the active ruler's domain, with a
/// per-cycle delta hint next to each value.
class ResourceBar extends StatelessWidget {
  const ResourceBar({super.key, required this.domain});

  final PlayerDomain domain;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.22)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _TreasuryCell(domain: domain),
            for (final type in ResourceType.values)
              if (type != ResourceType.crown) ...[
                const _BarSeparator(),
                _ResourceCell(
                  type: type,
                  amount: domain.resources[type],
                  delta: netPerCycle(domain.economy, type),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _BarSeparator extends StatelessWidget {
  const _BarSeparator();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 13),
      color: AppColors.hairline,
    );
  }
}

class _TreasuryCell extends StatelessWidget {
  const _TreasuryCell({required this.domain});

  final PlayerDomain domain;

  @override
  Widget build(BuildContext context) {
    final delta = netPerCycle(domain.economy, ResourceType.crown);
    return Semantics(
      label: '${AppStrings.gameTreasury}: ${domain.treasury} Crown',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF4A3718), Color(0xFF20170B)],
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
            ),
            child: const Icon(
              Icons.payments_rounded,
              size: 18,
              color: AppColors.goldBright,
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppStrings.gameTreasury.toUpperCase(),
                style: AppTextStyles.display(
                  size: 8.5,
                  weight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${domain.treasury}',
                    key: const Key('treasury-value'),
                    style: AppTextStyles.display(
                      size: 20,
                      weight: FontWeight.w700,
                      height: 1.0,
                      color: AppColors.goldPale,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 1),
                    child: Text(
                      ResourceType.crown.code,
                      style: AppTextStyles.display(
                        size: 10,
                        weight: FontWeight.w600,
                        color: AppColors.parchmentMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 1),
                    child: Text(
                      '${formatSigned(delta)} ${AppStrings.gamePerCycle}',
                      style: AppTextStyles.body(
                        size: 12.5,
                        color: _deltaColor(delta),
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResourceCell extends StatelessWidget {
  const _ResourceCell({
    required this.type,
    required this.amount,
    required this.delta,
  });

  final ResourceType type;
  final int amount;
  final int delta;

  @override
  Widget build(BuildContext context) {
    final accent = resourceColor(type);
    return Semantics(
      label: '${type.displayName}: $amount',
      child: Padding(
        key: Key('resource-${type.name}'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(resourceIcon(type), size: 15, color: accent),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$amount',
                      key: Key('resource-value-${type.name}'),
                      style: AppTextStyles.display(
                        size: 14.5,
                        weight: FontWeight.w700,
                        height: 1.0,
                        color: AppColors.parchment,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '${formatSigned(delta)} ${AppStrings.gamePerCycle}',
                      style: AppTextStyles.body(
                        size: 12,
                        color: _deltaColor(delta),
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  type.displayName.toUpperCase(),
                  style: AppTextStyles.display(
                    size: 8,
                    weight: FontWeight.w600,
                    letterSpacing: 1.1,
                    color: AppColors.ash,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Color _deltaColor(int delta) {
  if (delta > 0) return AppColors.sage;
  if (delta < 0) return AppColors.emberBright;
  return AppColors.ash;
}
