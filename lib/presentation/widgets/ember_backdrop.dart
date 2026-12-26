import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Full-screen atmospheric backdrop: a night gradient, drifting ash and
/// embers, and the silhouettes of a ruined citadel on the horizon.
///
/// The artwork is painted procedurally so the app ships without image assets
/// and stays crisp at any window size. The painting is static (no animation
/// controller), so it costs nothing per frame once rendered.
class EmberBackdrop extends StatelessWidget {
  const EmberBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.abyss,
      child: CustomPaint(painter: const _EmberBackdropPainter(), child: child),
    );
  }
}

class _EmberBackdropPainter extends CustomPainter {
  const _EmberBackdropPainter();

  static const Color _silhouetteFar = Color(0xFF140E0B);
  static const Color _silhouetteNear = Color(0xFF090706);
  static const Color _ashMote = Color(0xFFC9BFB2);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    _paintNightSky(canvas, size);
    _paintMotes(canvas, size);
    _paintCitadel(canvas, size);
    _paintForegroundShade(canvas, size);
  }

  void _paintNightSky(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // Night gradient: cold black overhead, warming toward the horizon.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF080706),
            Color(0xFF0E0C0A),
            Color(0xFF1A130E),
            Color(0xFF140E0A),
            Color(0xFF0B0807),
          ],
          stops: [0.0, 0.35, 0.70, 0.86, 1.0],
        ).createShader(rect),
    );

    // Cool night haze in the upper right.
    _radialGlow(canvas, Offset(w * 0.80, h * 0.14), w * 0.42, [
      const Color(0xFF33465A).withValues(alpha: 0.14),
      Colors.transparent,
    ]);

    // Faint antique-gold light behind the title area.
    _radialGlow(canvas, Offset(w * 0.24, h * 0.12), w * 0.36, [
      AppColors.gold.withValues(alpha: 0.07),
      Colors.transparent,
    ]);

    // Ember glow rising from behind the citadel.
    _radialGlow(
      canvas,
      Offset(w * 0.5, h * 0.86),
      math.max(w * 0.58, h * 0.62),
      [
        AppColors.emberBright.withValues(alpha: 0.16),
        AppColors.ember.withValues(alpha: 0.26),
        AppColors.emberDeep.withValues(alpha: 0.20),
        Colors.transparent,
      ],
      const [0.0, 0.22, 0.55, 1.0],
    );
  }

  void _radialGlow(
    Canvas canvas,
    Offset center,
    double radius,
    List<Color> colors, [
    List<double>? stops,
  ]) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: colors,
          stops: stops,
        ).createShader(rect),
    );
  }

  void _paintMotes(Canvas canvas, Size size) {
    // Fixed seed keeps the composition identical between runs and resizes.
    final random = math.Random(0xA5E5);
    final count = ((size.width * size.height) / 5600).clamp(36, 170).round();
    final scale = (size.shortestSide / 720).clamp(0.65, 1.25);

    for (var i = 0; i < count; i++) {
      final position = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final radius = (0.6 + random.nextDouble() * 1.5) * scale;
      final kind = random.nextDouble();

      if (kind < 0.20) {
        // Live ember with a soft halo.
        final alpha = 0.35 + random.nextDouble() * 0.4;
        final haloRadius = radius * 6;
        final haloRect = Rect.fromCircle(center: position, radius: haloRadius);
        canvas.drawCircle(
          position,
          haloRadius,
          Paint()
            ..shader = RadialGradient(
              colors: [
                AppColors.emberBright.withValues(alpha: alpha * 0.45),
                Colors.transparent,
              ],
            ).createShader(haloRect),
        );
        canvas.drawCircle(
          position,
          radius,
          Paint()..color = AppColors.goldPale.withValues(alpha: alpha),
        );
      } else if (kind < 0.52) {
        // Gilded dust catching the light.
        canvas.drawCircle(
          position,
          radius * 0.7,
          Paint()
            ..color = AppColors.gold.withValues(
              alpha: 0.14 + random.nextDouble() * 0.24,
            ),
        );
      } else {
        // Cool ash flake.
        canvas.drawCircle(
          position,
          radius * 0.75,
          Paint()
            ..color = _ashMote.withValues(
              alpha: 0.04 + random.nextDouble() * 0.12,
            ),
        );
      }
    }
  }

  void _paintCitadel(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizon = h * 0.86;

    // The citadel is composed on a centred stage so it stays grouped on wide
    // windows and never overpowers tall, narrow ones.
    final stageWidth = math.min(w, h * 2.1);
    final originX = (w - stageWidth) / 2;
    final unit = math.min(h, stageWidth * 0.8);

    double x(double fraction) => originX + stageWidth * fraction;
    double base(double offset) => horizon + unit * offset;

    final farPaint = Paint()..color = _silhouetteFar;
    final emberPaint = Paint()
      ..color = AppColors.emberBright.withValues(alpha: 0.55);

    // Left keep.
    _paintHall(
      canvas,
      farPaint,
      centerX: x(0.20),
      baseY: base(0.045),
      width: unit * 0.12,
      height: unit * 0.075,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.105),
      baseY: base(0.05),
      width: unit * 0.036,
      height: unit * 0.18,
      spire: unit * 0.065,
      lit: true,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.155),
      baseY: base(0.05),
      width: unit * 0.052,
      height: unit * 0.25,
      spire: unit * 0.085,
      lit: true,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.215),
      baseY: base(0.05),
      width: unit * 0.034,
      height: unit * 0.16,
      spire: unit * 0.055,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.27),
      baseY: base(0.05),
      width: unit * 0.026,
      height: unit * 0.11,
      spire: unit * 0.045,
      lit: true,
    );

    // Right cathedral and watchtower.
    _paintHall(
      canvas,
      farPaint,
      centerX: x(0.74),
      baseY: base(0.04),
      width: unit * 0.16,
      height: unit * 0.10,
    );
    _paintHall(
      canvas,
      farPaint,
      centerX: x(0.888),
      baseY: base(0.05),
      width: unit * 0.075,
      height: unit * 0.06,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.675),
      baseY: base(0.045),
      width: unit * 0.038,
      height: unit * 0.17,
      spire: unit * 0.065,
      lit: true,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.735),
      baseY: base(0.04),
      width: unit * 0.062,
      height: unit * 0.27,
      spire: unit * 0.11,
      lit: true,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.80),
      baseY: base(0.045),
      width: unit * 0.036,
      height: unit * 0.15,
      spire: unit * 0.06,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.85),
      baseY: base(0.05),
      width: unit * 0.028,
      height: unit * 0.11,
      spire: unit * 0.05,
      lit: true,
    );
    _paintTower(
      canvas,
      farPaint,
      emberPaint,
      centerX: x(0.935),
      baseY: base(0.05),
      width: unit * 0.034,
      height: unit * 0.16,
      spire: unit * 0.06,
      lit: true,
    );

    // Far ridge that the citadel rises from.
    final ridge = Path()
      ..moveTo(0, h)
      ..lineTo(0, horizon + unit * 0.02)
      ..quadraticBezierTo(
        w * 0.16,
        horizon - unit * 0.045,
        w * 0.34,
        horizon + unit * 0.015,
      )
      ..quadraticBezierTo(
        w * 0.50,
        horizon + unit * 0.065,
        w * 0.68,
        horizon + unit * 0.005,
      )
      ..quadraticBezierTo(
        w * 0.84,
        horizon - unit * 0.05,
        w,
        horizon + unit * 0.03,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(ridge, farPaint);

    // Near hill, almost black, anchoring the bottom edge.
    final nearHill = Path()
      ..moveTo(0, h)
      ..lineTo(0, horizon + unit * 0.11)
      ..quadraticBezierTo(
        w * 0.22,
        horizon + unit * 0.055,
        w * 0.46,
        horizon + unit * 0.10,
      )
      ..quadraticBezierTo(
        w * 0.72,
        horizon + unit * 0.145,
        w,
        horizon + unit * 0.07,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(nearHill, Paint()..color = _silhouetteNear);
  }

  void _paintHall(
    Canvas canvas,
    Paint paint, {
    required double centerX,
    required double baseY,
    required double width,
    required double height,
  }) {
    final left = centerX - width / 2;
    final top = baseY - height;
    canvas.drawRect(Rect.fromLTRB(left, top, left + width, baseY), paint);

    // Battlements along the roofline.
    final merlonCount = math.max(3, (width / (height * 0.34)).round());
    final merlonWidth = width / (merlonCount * 2 - 1);
    final merlonHeight = merlonWidth * 0.9;
    for (var i = 0; i < merlonCount; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          left + i * merlonWidth * 2,
          top - merlonHeight,
          merlonWidth,
          merlonHeight + 1,
        ),
        paint,
      );
    }
  }

  void _paintTower(
    Canvas canvas,
    Paint paint,
    Paint emberPaint, {
    required double centerX,
    required double baseY,
    required double width,
    required double height,
    required double spire,
    bool lit = false,
  }) {
    final left = centerX - width / 2;
    final top = baseY - height;

    // Shaft.
    canvas.drawRect(Rect.fromLTRB(left, top, left + width, baseY), paint);

    // Overhanging parapet.
    final capWidth = width * 1.24;
    final capHeight = width * 0.20;
    canvas.drawRect(
      Rect.fromLTWH(
        centerX - capWidth / 2,
        top - capHeight * 0.55,
        capWidth,
        capHeight,
      ),
      paint,
    );

    // Needle spire.
    final spireBase = top - capHeight * 0.4;
    final spirePath = Path()
      ..moveTo(centerX - capWidth * 0.56, spireBase)
      ..lineTo(centerX, spireBase - spire)
      ..lineTo(centerX + capWidth * 0.56, spireBase)
      ..close();
    canvas.drawPath(spirePath, paint);

    if (lit) {
      // A single lit arrow slit gives the silhouette a sense of life.
      final windowWidth = math.max(2.0, width * 0.16);
      final windowHeight = math.max(4.0, height * 0.075);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(centerX, top + height * 0.30),
            width: windowWidth,
            height: windowHeight,
          ),
          Radius.circular(windowWidth * 0.45),
        ),
        emberPaint,
      );
    }
  }

  void _paintForegroundShade(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // Soft ground fade to anchor the footer.
    final groundRect = Rect.fromLTWH(0, h * 0.80, w, h * 0.20);
    canvas.drawRect(
      groundRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.abyss.withValues(alpha: 0),
            AppColors.abyss.withValues(alpha: 0.62),
          ],
        ).createShader(groundRect),
    );

    // Vignette that draws the eye toward the title and menu.
    final vignetteRect = Rect.fromCircle(
      center: Offset(w * 0.5, h * 0.5),
      radius: math.max(w, h) * 0.78,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.66),
          ],
          stops: const [0.0, 0.56, 1.0],
        ).createShader(vignetteRect),
    );
  }

  @override
  bool shouldRepaint(covariant _EmberBackdropPainter oldDelegate) => false;
}
