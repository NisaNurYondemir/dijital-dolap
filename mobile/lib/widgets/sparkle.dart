import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Altın parıltı renkleri (planlı hafta vurgusu).
class SparkleColors {
  static const gold = Color(0xFFE8B04B);
  static const honey = Color(0xFFF6D98B);
  static const glow = Color(0x66F6D98B);

  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFF9E3A3), Color(0xFFE8B04B), Color(0xFFC8955A)],
  );
}

/// Çocuğunun üzerinde yanıp sönen küçük yıldızlar çizer.
///
/// [count] yıldız, [seed] ile sabit konumlarda; her biri farklı fazda
/// parlayıp söner. Animasyon kapalıysa (testler, erişilebilirlik)
/// yıldızlar sabit görünür.
class Sparkle extends StatefulWidget {
  const Sparkle({
    super.key,
    required this.child,
    this.count = 3,
    this.seed = 0,
    this.color = Colors.white,
    this.maxSize = 7,
  });

  final Widget child;
  final int count;
  final int seed;
  final Color color;
  final double maxSize;

  @override
  State<Sparkle> createState() => _SparkleState();
}

class _SparkleState extends State<Sparkle> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _c.stop();
      _c.value = 0.3;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(
                painter: _SparklePainter(
                  t: _c.value,
                  count: widget.count,
                  seed: widget.seed,
                  color: widget.color,
                  maxSize: widget.maxSize,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SparklePainter extends CustomPainter {
  _SparklePainter({
    required this.t,
    required this.count,
    required this.seed,
    required this.color,
    required this.maxSize,
  });

  final double t;
  final int count;
  final int seed;
  final Color color;
  final double maxSize;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    for (var i = 0; i < count; i++) {
      // Yıldızlar metnin üstüne binmesin: kenar şeritlerine yerleşir.
      final side = i.isEven ? 0.02 : 0.80;
      final pos = Offset(
        size.width * (side + 0.18 * rnd.nextDouble()),
        size.height * (0.08 + 0.84 * rnd.nextDouble()),
      );
      final phase = (t + i / count + rnd.nextDouble() * 0.3) % 1.0;
      final pulse = math.sin(phase * math.pi); // 0 → 1 → 0
      if (pulse < 0.05) continue;
      final r = maxSize * (0.45 + 0.55 * pulse) / 2;
      final paint = Paint()
        ..color = color.withValues(alpha: 0.35 + 0.65 * pulse);
      // Dört köşeli yıldız
      final path = Path()
        ..moveTo(pos.dx, pos.dy - r)
        ..quadraticBezierTo(pos.dx, pos.dy, pos.dx + r, pos.dy)
        ..quadraticBezierTo(pos.dx, pos.dy, pos.dx, pos.dy + r)
        ..quadraticBezierTo(pos.dx, pos.dy, pos.dx - r, pos.dy)
        ..quadraticBezierTo(pos.dx, pos.dy, pos.dx, pos.dy - r)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.t != t;
}
