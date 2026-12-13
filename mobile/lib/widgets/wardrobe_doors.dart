import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ekranı kaplayan iki kanatlı ahşap dolap kapağı.
///
/// [closed] 1 iken kapaklar kapalıdır, 0'a doğru menteşelerinden (dış
/// kenarlar) dönerek açılır ve alttaki içeriği ortaya çıkarır. Açılış
/// ekranında ve giriş/çıkış geçişlerinde yükleme ekranı olarak kullanılır.
class WardrobeDoors extends StatelessWidget {
  const WardrobeDoors({super.key, required this.closed, this.center});

  /// 1 = kapalı, 0 = tamamen açık.
  final double closed;

  /// Kapaklar kapalıyken ortada görünen içerik (logo, yazı).
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    if (closed <= 0) return const SizedBox.shrink();
    final open = 1 - closed;
    final angle = open * 1.48; // ~85°
    // Kapak açılırken içerik önce hafif gölgede kalır.
    final innerShade = 0.45 * closed * closed;
    final centerOpacity = ((closed - 0.8) / 0.2).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, c) {
        final half = c.maxWidth / 2;
        Widget door(bool left) {
          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0011)
            ..rotateY(left ? angle : -angle);
          return Positioned(
            left: left ? 0 : half,
            top: 0,
            bottom: 0,
            width: half,
            child: Transform(
              alignment: left ? Alignment.centerLeft : Alignment.centerRight,
              transform: m,
              child: CustomPaint(
                painter: WardrobeDoorPainter(left: left, shade: open * 0.35),
              ),
            ),
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: const Color(0xFF2E2018).withValues(alpha: innerShade),
            ),
            door(true),
            door(false),
            if (center != null && centerOpacity > 0)
              Opacity(
                opacity: centerOpacity,
                child: Align(
                  alignment: const Alignment(0, -0.25),
                  child: center,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Tek bir dolap kapağını (panel çerçeveleri, damarlar, kulp) çizer.
class WardrobeDoorPainter extends CustomPainter {
  const WardrobeDoorPainter({required this.left, this.shade = 0});

  /// Sol kanat mı (menteşe solda, kulp sağda)?
  final bool left;

  /// Açılırken kapağı karartan ek gölge (0-1).
  final double shade;

  static const _woodDark = Color(0xFFA8743F);
  static const _woodLight = Color(0xFFCB9C64);
  static const _frame = Color(0xFF6B4A33);
  static const _groove = Color(0xFF8E5F35);
  static const _highlight = Color(0x40FFF3DC);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Dış kenar (menteşe) koyu, iç kenar (kulp) açık: hafif hacim hissi.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: const [_woodDark, _woodLight],
        ).createShader(rect),
    );

    // Damarlar
    final rnd = math.Random(left ? 3 : 11);
    final grain = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 26; i++) {
      final x = rnd.nextDouble() * size.width;
      final amp = 2 + rnd.nextDouble() * 6;
      final freq = 0.005 + rnd.nextDouble() * 0.012;
      final phase = rnd.nextDouble() * math.pi * 2;
      grain
        ..strokeWidth = 0.8 + rnd.nextDouble() * 1.6
        ..color = const Color(0xFF7A4E2A)
            .withValues(alpha: 0.06 + rnd.nextDouble() * 0.1);
      final p = Path()..moveTo(x, 0);
      for (double y = 20; y <= size.height + 20; y += 20) {
        p.lineTo(x + amp * math.sin(y * freq + phase), y);
      }
      canvas.drawPath(p, grain);
    }

    // Paneller: üstte uzun, altta kısa; oyuk + ışık çizgisi
    final padX = size.width * 0.14;
    final panels = [
      Rect.fromLTRB(
        padX,
        size.height * 0.07,
        size.width - padX,
        size.height * 0.58,
      ),
      Rect.fromLTRB(
        padX,
        size.height * 0.64,
        size.width - padX,
        size.height * 0.93,
      ),
    ];
    for (final r in panels) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
      canvas.drawRRect(rr, Paint()..color = const Color(0x14FFFFFF));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = _groove,
      );
      canvas.drawRRect(
        rr.deflate(4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = _highlight,
      );
    }

    // Çerçeve: dış kenar kalın, iç kenar (iki kanadın birleştiği yer) ince
    final frame = Paint()..color = _frame;
    canvas.drawRect(
      left
          ? Rect.fromLTWH(0, 0, 6, size.height)
          : Rect.fromLTWH(size.width - 6, 0, 6, size.height),
      frame,
    );
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 6), frame);
    canvas.drawRect(Rect.fromLTWH(0, size.height - 6, size.width, 6), frame);
    canvas.drawRect(
      left
          ? Rect.fromLTWH(size.width - 2, 0, 2, size.height)
          : Rect.fromLTWH(0, 0, 2, size.height),
      Paint()..color = const Color(0xFF4E3424),
    );

    // Pirinç kulp
    final knob = Offset(left ? size.width - 22 : 22, size.height * 0.61);
    canvas.drawCircle(
      knob.translate(1.5, 2.5),
      10,
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawCircle(
      knob,
      10,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.35),
          colors: [Color(0xFFF7E2B5), Color(0xFFB98A3E)],
        ).createShader(Rect.fromCircle(center: knob, radius: 10)),
    );

    if (shade > 0) {
      canvas.drawRect(
        rect,
        Paint()..color = Colors.black.withValues(alpha: shade.clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(WardrobeDoorPainter old) =>
      old.left != left || old.shade != shade;
}
