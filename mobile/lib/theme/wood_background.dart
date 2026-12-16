import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'package:dijital_dolap/theme/app_theme.dart';

/// Krem zemin üzerine çok silik, dikey ahşap tahta deseni çizer.
///
/// Desen sabit tohumlu rastgelelikle üretilir; her çizimde aynı görünür ve
/// [RepaintBoundary] sayesinde sayfa içeriği değiştikçe yeniden çizilmez.
class WoodBackground extends StatelessWidget {
  const WoodBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(painter: WoodGrainPainter()),
          ),
        ),
        child,
      ],
    );
  }
}

class WoodGrainPainter extends CustomPainter {
  const WoodGrainPainter({
    this.base = AppColors.chalk,
    this.grain = const Color(0xFF8B6A48),
    this.strength = 1.0,
  });

  final Color base;
  final Color grain;

  /// Desenin belirginliği (1 = varsayılan, çok silik).
  final double strength;

  static const double _plankWidth = 132;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    if (size.isEmpty) return;

    final rnd = math.Random(7);
    final seam = Paint()
      ..color = grain.withValues(alpha: 0.075 * strength)
      ..strokeWidth = 1.2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (double x0 = 0; x0 < size.width + _plankWidth; x0 += _plankWidth) {
      // Tahtalar arası derz çizgisi
      canvas.drawLine(Offset(x0, 0), Offset(x0, size.height), seam);

      // Tahta içindeki damarlar: hafif dalgalı dikey çizgiler
      final count = 7 + rnd.nextInt(4);
      for (var i = 0; i < count; i++) {
        final baseX = x0 + 8 + rnd.nextDouble() * (_plankWidth - 16);
        final amp = 1.5 + rnd.nextDouble() * 4.5;
        final freq = 0.004 + rnd.nextDouble() * 0.01;
        final phase = rnd.nextDouble() * math.pi * 2;
        final drift = (rnd.nextDouble() - 0.5) * 0.02;
        line
          ..strokeWidth = 0.6 + rnd.nextDouble() * 1.4
          ..color = grain.withValues(
            alpha: (0.025 + rnd.nextDouble() * 0.04) * strength,
          );
        final path = Path()..moveTo(baseX + amp * math.sin(phase), -8);
        for (double y = 16; y <= size.height + 24; y += 24) {
          path.lineTo(baseX + amp * math.sin(y * freq + phase) + y * drift, y);
        }
        canvas.drawPath(path, line);
      }

      // Ara sıra küçük bir budak
      if (rnd.nextDouble() < 0.55) {
        final c = Offset(
          x0 + 20 + rnd.nextDouble() * (_plankWidth - 40),
          rnd.nextDouble() * size.height,
        );
        final knot = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = grain.withValues(alpha: 0.05 * strength);
        for (var r = 1; r <= 4; r++) {
          canvas.drawOval(
            Rect.fromCenter(center: c, width: 6.0 * r, height: 16.0 * r),
            knot,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(WoodGrainPainter old) =>
      old.base != base || old.grain != grain || old.strength != strength;
}

/// Her sayfanın arkasına ahşap desenli zemini koyan sayfa geçişi.
///
/// Scaffold arka planı temada şeffaf olduğundan desen tüm sayfalarda görünür;
/// zemin sayfayla birlikte hareket ettiği için geçişte alttaki sayfa
/// içeriği üst sayfanın arkasından görünmez.
class WoodPageTransitionsBuilder extends PageTransitionsBuilder {
  const WoodPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Flutter'ın platform varsayılanlarıyla aynı geçişler korunur.
    final PageTransitionsBuilder inner = switch (Theme.of(context).platform) {
      TargetPlatform.android => const PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.iOS ||
      TargetPlatform.macOS => const CupertinoPageTransitionsBuilder(),
      _ => const ZoomPageTransitionsBuilder(),
    };
    return inner.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      WoodBackground(child: child),
    );
  }
}
