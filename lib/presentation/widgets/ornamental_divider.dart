import 'dart:math' show pi;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A fine gold rule with a central diamond used to separate hero content.
class OrnamentalDivider extends StatelessWidget {
  const OrnamentalDivider({
    super.key,
    this.width = 280,
    this.color = AppColors.gold,
  });

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: 12,
        child: Row(
          children: [
            Expanded(child: _Wing(color: color, reverse: false)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Transform.rotate(
                angle: pi / 4,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    border: Border.all(color: color, width: 1.2),
                  ),
                ),
              ),
            ),
            Expanded(child: _Wing(color: color, reverse: true)),
          ],
        ),
      ),
    );
  }
}

class _Wing extends StatelessWidget {
  const _Wing({required this.color, required this.reverse});

  final Color color;
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: reverse ? Alignment.centerRight : Alignment.centerLeft,
          end: reverse ? Alignment.centerLeft : Alignment.centerRight,
          colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.65)],
        ),
      ),
    );
  }
}
