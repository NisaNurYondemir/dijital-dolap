import 'dart:math' as math;

import 'package:flutter/material.dart';

/// İki elinde birer askı tutan, bir ona bir diğerine bakıp düşünen beyaz
/// ayıcık. Etrafında soru işaretleri belirip yükselir. Kıyafet analizi
/// sürerken bekleme animasyonu olarak kullanılır.
class ThinkingBear extends StatefulWidget {
  const ThinkingBear({super.key, this.size = 170});

  /// Genişlik (yükseklik orantılı hesaplanır).
  final double size;

  @override
  State<ThinkingBear> createState() => _ThinkingBearState();
}

class _ThinkingBearState extends State<ThinkingBear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Ayıcık kıyafetleri inceliyor',
      child: SizedBox(
        width: widget.size,
        height:
            widget.size * BearPainter.designHeight / BearPainter.designWidth,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: BearPainter(_c.value)),
        ),
      ),
    );
  }
}

class BearPainter extends CustomPainter {
  BearPainter(this.t);

  /// Döngü içindeki konum (0-1).
  final double t;

  static const double designWidth = 240;
  static const double designHeight = 228;

  static const _fur = Color(0xFFFFFFFF);
  static const _furShade = Color(0xFFF3ECE3);
  static const _outline = Color(0xFFD9CBBA);
  static const _innerEar = Color(0xFFF2D2C6);
  static const _eye = Color(0xFF2B1D14);
  static const _nose = Color(0xFF3A281C);
  static const _muzzle = Color(0xFFF6EEE5);
  static const _cheek = Color(0xFFF4C3B3);
  static const _hangerWood = Color(0xFF8B5E3C);
  static const _hook = Color(0xFF9C8F82);
  static const _shirt = Color(0xFFD98C5F);
  static const _sweater = Color(0xFF8FA98C);
  static const _questionColor = Color(0xFFB8854F);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / designWidth, size.height / designHeight);

    // Bakış yönü: -1 sol askı, +1 sağ askı; uçlarda biraz bekler.
    final s = math.sin(2 * math.pi * t);
    final look = s.sign * math.pow(s.abs(), 0.55).toDouble();
    final liftL = 9 * math.max(0.0, -look).toDouble();
    final liftR = 9 * math.max(0.0, look).toDouble();

    // Gölge
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(120, 220), width: 120, height: 12),
      Paint()..color = const Color(0x1A4A3426),
    );

    // Gövde ve ayaklar
    _blob(
      canvas,
      Rect.fromCenter(center: const Offset(98, 210), width: 34, height: 20),
    );
    _blob(
      canvas,
      Rect.fromCenter(center: const Offset(142, 210), width: 34, height: 20),
    );
    _blob(
      canvas,
      Rect.fromCenter(center: const Offset(120, 170), width: 94, height: 90),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(120, 178), width: 56, height: 52),
      Paint()..color = _furShade,
    );

    // Kollar + askılar
    final pawL = Offset(44, 112 - liftL);
    final pawR = Offset(196, 112 - liftR);
    _arm(canvas, const Offset(90, 150), pawL);
    _arm(canvas, const Offset(150, 150), pawR);
    final sway = 0.05 * math.sin(4 * math.pi * t);
    _hanger(canvas, pawL, _shirt, sway, sweater: false);
    _hanger(canvas, pawR, _sweater, -sway, sweater: true);
    _paw(canvas, pawL);
    _paw(canvas, pawR);

    // Kafa: bakılan askıya doğru döner ve hafif eğilir
    canvas.save();
    canvas.translate(120, 132);
    canvas.rotate(0.12 * look);
    canvas.translate(-120, -132);
    final head = Offset(120 + 4 * look, 90);
    final dx = 8 * look;
    for (final side in [-1.0, 1.0]) {
      final ear = head + Offset(31 * side + dx * 0.3, -31);
      _blob(canvas, Rect.fromCircle(center: ear, radius: 15));
      canvas.drawCircle(ear, 8, Paint()..color = _innerEar);
    }
    _blob(canvas, Rect.fromCenter(center: head, width: 90, height: 80));
    for (final side in [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: head + Offset(27 * side + dx * 0.7, 13),
          width: 16,
          height: 9,
        ),
        Paint()..color = _cheek.withValues(alpha: 0.8),
      );
    }
    _eyes(canvas, head, dx, look);
    final m = head + Offset(dx * 0.85, 16);
    canvas.drawOval(
      Rect.fromCenter(center: m, width: 36, height: 27),
      Paint()..color = _muzzle,
    );
    canvas.drawOval(
      Rect.fromCenter(center: m.translate(0, -6), width: 14, height: 10),
      Paint()..color = _nose,
    );
    final mouth = Path()
      ..moveTo(m.dx, m.dy - 1)
      ..quadraticBezierTo(m.dx, m.dy + 5, m.dx - 6, m.dy + 7)
      ..moveTo(m.dx, m.dy - 1)
      ..quadraticBezierTo(m.dx, m.dy + 5, m.dx + 6, m.dy + 7);
    canvas.drawPath(
      mouth,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = _nose,
    );
    canvas.restore();

    // Soru işaretleri
    const anchors = [Offset(170, 56), Offset(66, 50), Offset(148, 30)];
    for (var k = 0; k < 3; k++) {
      final life = (t * 2 + k / 3) % 1.0;
      final a = math.sin(math.pi * life);
      final p =
          anchors[k] + Offset(4 * math.sin(2 * math.pi * life + k), -30 * life);
      _question(canvas, p, 0.75 + 0.45 * life, a, k.isEven ? 0.18 : -0.18);
    }

    canvas.restore();
  }

  void _blob(Canvas canvas, Rect r) {
    canvas.drawOval(r.inflate(2.5), Paint()..color = _outline);
    canvas.drawOval(r, Paint()..color = _fur);
  }

  void _arm(Canvas canvas, Offset from, Offset to) {
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = _outline
        ..strokeWidth = 26
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = _fur
        ..strokeWidth = 21
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paw(Canvas canvas, Offset c) {
    _blob(canvas, Rect.fromCircle(center: c, radius: 12));
  }

  void _hanger(
    Canvas canvas,
    Offset paw,
    Color cloth,
    double sway, {
    required bool sweater,
  }) {
    canvas.save();
    canvas.translate(paw.dx, paw.dy);
    canvas.rotate(sway);

    // Kanca (patinin üstünde görünür)
    canvas.drawPath(
      Path()
        ..moveTo(0, 6)
        ..lineTo(0, -12)
        ..arcToPoint(
          const Offset(10, -14),
          radius: const Radius.circular(6),
          clockwise: true,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = _hook,
    );

    // Giysi
    final g = Path();
    if (sweater) {
      g
        ..moveTo(-26, 26)
        ..lineTo(-38, 34)
        ..lineTo(-40, 74)
        ..lineTo(-31, 75)
        ..lineTo(-28, 46)
        ..lineTo(-24, 80)
        ..lineTo(24, 80)
        ..lineTo(28, 46)
        ..lineTo(31, 75)
        ..lineTo(40, 74)
        ..lineTo(38, 34)
        ..lineTo(26, 26)
        ..quadraticBezierTo(0, 34, -26, 26);
    } else {
      g
        ..moveTo(-26, 26)
        ..lineTo(-40, 38)
        ..lineTo(-32, 50)
        ..lineTo(-24, 44)
        ..lineTo(-24, 80)
        ..lineTo(24, 80)
        ..lineTo(24, 44)
        ..lineTo(32, 50)
        ..lineTo(40, 38)
        ..lineTo(26, 26)
        ..quadraticBezierTo(0, 36, -26, 26);
    }
    g.close();
    canvas.drawPath(g, Paint()..color = cloth);
    final darker = Color.lerp(cloth, Colors.black, 0.18)!;
    canvas.drawPath(
      g,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..color = darker,
    );
    if (sweater) {
      // Örgü çizgileri
      final knit = Paint()
        ..strokeWidth = 1.4
        ..color = darker.withValues(alpha: 0.5);
      for (final x in [-12.0, 0.0, 12.0]) {
        canvas.drawLine(Offset(x, 40), Offset(x, 76), knit);
      }
      canvas.drawLine(
        const Offset(-24, 72),
        const Offset(24, 72),
        knit..strokeWidth = 3,
      );
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(-8, 30)
          ..quadraticBezierTo(0, 40, 8, 30),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = darker,
      );
    }

    // Askı gövdesi
    final hanger = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _hangerWood;
    canvas.drawPath(
      Path()
        ..moveTo(-34, 28)
        ..lineTo(0, 6)
        ..lineTo(34, 28)
        ..close(),
      hanger,
    );
    canvas.restore();
  }

  void _eyes(Canvas canvas, Offset head, double dx, double look) {
    // Döngünün ortasında (bakış değişirken) kısa bir göz kırpma
    final blink = (t > 0.48 && t < 0.53) || t > 0.98 || t < 0.03;
    for (final side in [-1.0, 1.0]) {
      final e = head + Offset(15 * side + dx * 1.1, -3);
      if (blink) {
        canvas.drawLine(
          e.translate(-5, 0),
          e.translate(5, 0),
          Paint()
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..color = _eye,
        );
      } else {
        canvas.drawCircle(e, 5.5, Paint()..color = _eye);
        canvas.drawCircle(
          e.translate(1.8 + look, -2),
          1.8,
          Paint()..color = _fur,
        );
      }
      // Düşünürken bakılan taraftaki kaş kalkar
      final raised = (side * look).clamp(0.0, 1.0);
      final b = e.translate(0, -11 - 4 * raised);
      canvas.drawPath(
        Path()
          ..moveTo(b.dx - 6, b.dy + 2)
          ..quadraticBezierTo(b.dx, b.dy - 3 * raised - 1, b.dx + 6, b.dy + 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = _outline,
      );
    }
  }

  void _question(
    Canvas canvas,
    Offset at,
    double scale,
    double alpha,
    double tilt,
  ) {
    if (alpha <= 0.02) return;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(tilt);
    canvas.scale(scale);
    final color = _questionColor.withValues(alpha: alpha);
    canvas.drawPath(
      Path()
        ..moveTo(-6, -6)
        ..arcTo(
          Rect.fromCircle(center: const Offset(0, -6), radius: 6),
          math.pi,
          math.pi * 1.25,
          false,
        )
        ..quadraticBezierTo(0, 0, 0, 4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.drawCircle(const Offset(0, 10.5), 2.2, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BearPainter old) => old.t != t;
}
