import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Painted crest used above the title: a heraldic crown set in a gold
/// medallion. Drawn procedurally so no image asset is required.
class CrownEmblem extends StatelessWidget {
  const CrownEmblem({super.key, this.size = 78});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: const _CrownEmblemPainter()),
    );
  }
}

class _CrownEmblemPainter extends CustomPainter {
  const _CrownEmblemPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final extent = size.shortestSide;
    if (extent <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = extent * 0.44;

    _paintHalo(canvas, center, extent);
    _paintMedallion(canvas, center, radius, extent);
    _paintCrown(canvas, center, extent);
  }

  void _paintHalo(Canvas canvas, Offset center, double extent) {
    final haloRadius = extent * 0.54;
    final haloRect = Rect.fromCircle(center: center, radius: haloRadius);
    canvas.drawCircle(
      center,
      haloRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Colors.transparent,
            AppColors.gold.withValues(alpha: 0.26),
            AppColors.ember.withValues(alpha: 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 0.78, 0.86, 0.93, 1.0],
        ).createShader(haloRect),
    );
  }

  void _paintMedallion(
    Canvas canvas,
    Offset center,
    double radius,
    double extent,
  ) {
    final faceRect = Rect.fromCircle(center: center, radius: radius);

    // Dark face, lit from the upper left.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1.15,
          colors: [Color(0xFF2A2119), Color(0xFF15100C), Color(0xFF0A0806)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(faceRect),
    );

    // Warm light pooling behind the crown.
    final glowCenter = center.translate(0, extent * 0.02);
    final glowRadius = extent * 0.32;
    canvas.drawCircle(
      glowCenter,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [AppColors.gold.withValues(alpha: 0.20), Colors.transparent],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: glowRadius)),
    );

    // Double gold ring.
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = extent * 0.018
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.goldPale,
          AppColors.gold,
          AppColors.goldDeep,
          AppColors.gold,
        ],
        stops: [0.0, 0.35, 0.7, 1.0],
      ).createShader(faceRect);
    canvas.drawCircle(center, radius, ringPaint);
    canvas.drawCircle(
      center,
      radius - extent * 0.052,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = extent * 0.008
        ..color = AppColors.gold.withValues(alpha: 0.35),
    );
  }

  void _paintCrown(Canvas canvas, Offset center, double extent) {
    // The crown is authored in a small unit space (roughly 2.2 wide by 1.4
    // tall, centred on the origin) and scaled to the medallion.
    canvas.save();
    canvas.translate(center.dx, center.dy + extent * 0.015);
    canvas.scale(extent * 0.23);

    // Crown body with three peaks.
    final body = Path()
      ..moveTo(-1.02, 0.26)
      ..lineTo(-1.02, -0.40)
      ..lineTo(-0.46, -0.02)
      ..lineTo(0.0, -0.62)
      ..lineTo(0.46, -0.02)
      ..lineTo(1.02, -0.40)
      ..lineTo(1.02, 0.26)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.goldBright, AppColors.gold, AppColors.goldDeep],
          stops: [0.0, 0.55, 1.0],
        ).createShader(const Rect.fromLTRB(-1.15, -0.8, 1.15, 0.65)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.045
        ..strokeJoin = StrokeJoin.round
        ..color = AppColors.goldPale.withValues(alpha: 0.55),
    );

    // Brow band.
    final band = RRect.fromLTRBR(
      -1.08,
      0.24,
      1.08,
      0.60,
      const Radius.circular(0.07),
    );
    canvas.drawRRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.gold, AppColors.goldDeep],
        ).createShader(const Rect.fromLTRB(-1.1, 0.2, 1.1, 0.62)),
    );
    canvas.drawRRect(
      band,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.05
        ..color = AppColors.goldPale.withValues(alpha: 0.7),
    );

    // Jewels set into the band: a garnet between two gold studs.
    _paintJewel(
      canvas,
      center: const Offset(0, 0.42),
      radius: 0.10,
      color: AppColors.ember,
    );
    _paintJewel(
      canvas,
      center: const Offset(-0.58, 0.42),
      radius: 0.075,
      color: AppColors.goldDeep,
    );
    _paintJewel(
      canvas,
      center: const Offset(0.58, 0.42),
      radius: 0.075,
      color: AppColors.goldDeep,
    );

    // Pearls crowning each peak.
    _paintOrb(canvas, const Offset(-1.02, -0.46), 0.115);
    _paintOrb(canvas, const Offset(0.0, -0.68), 0.135);
    _paintOrb(canvas, const Offset(1.02, -0.46), 0.115);

    canvas.restore();
  }

  void _paintJewel(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
  }) {
    canvas.drawCircle(center, radius, Paint()..color = color);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.03
        ..color = AppColors.goldPale.withValues(alpha: 0.65),
    );
  }

  void _paintOrb(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(center, radius, Paint()..color = AppColors.goldBright);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.03
        ..color = AppColors.goldPale,
    );
    canvas.drawCircle(
      center.translate(-radius * 0.32, -radius * 0.32),
      radius * 0.28,
      Paint()..color = AppColors.goldPale.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _CrownEmblemPainter oldDelegate) => false;
}
