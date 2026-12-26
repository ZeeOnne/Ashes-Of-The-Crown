import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Persistent notice shown on every online multiplayer screen.
///
/// Explains that play is direct over the local network and reminds players
/// about LAN reachability and Windows Firewall.
class NetworkingNotice extends StatelessWidget {
  const NetworkingNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.emberDeep.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.ember.withValues(alpha: 0.55),
          width: 1.0,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lan_rounded, size: 18, color: AppColors.goldBright),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.networkingNoticeTitle,
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: AppColors.goldPale,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  AppStrings.networkingNoticeDetail,
                  style: AppTextStyles.body(
                    size: 12.5,
                    color: AppColors.parchmentMuted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
