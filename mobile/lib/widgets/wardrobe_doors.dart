import 'package:flutter/material.dart';

import 'package:dijital_dolap/theme/app_palette.dart';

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
    final colors = context.colors;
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Doku yüklenene kadar kapak rengi görünür.
                  ColoredBox(color: colors.doorGroove),
                  Transform.flip(
                    flipX: !left,
                    child: Image.asset(
                      colors.doorAsset,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                  CustomPaint(
                    painter: WardrobeDoorPainter(
                      left: left,
                      groove: colors.doorGroove,
                      highlight: colors.doorHighlight,
                      shade: open * 0.35,
                    ),
                  ),
                ],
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

/// Ahşap dokunun üstüne kapağın oymalarını, çerçevesini ve kulpunu çizer.
class WardrobeDoorPainter extends CustomPainter {
  const WardrobeDoorPainter({
    required this.left,
    required this.groove,
    required this.highlight,
    this.shade = 0,
  });

  /// Oyuk ve çerçeve rengi ile oyuğun ışık alan kenarı.
  final Color groove;
  final Color highlight;

  /// Sol kanat mı (menteşe solda, kulp sağda)?
  final bool left;

  /// Açılırken kapağı karartan ek gölge (0-1).
  final double shade;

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
          colors: const [
            Color(0x55000000),
            Color(0x00000000),
            Color(0x18FFFFFF),
          ],
        ).createShader(rect),
    );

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
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(5));
      Paint line(Color color, double width) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color;
      canvas.drawRRect(
        rr,
        line(groove.withValues(alpha: 0.55), 7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawRRect(rr, line(groove.withValues(alpha: 0.85), 2));
      // Işık sol üstten: oyuğun alt ve sağ kenarı parlar.
      canvas.drawLine(
        r.bottomLeft.translate(4, 4),
        r.bottomRight.translate(0, 4),
        line(highlight, 1.6),
      );
      canvas.drawLine(
        r.topRight.translate(4, 4),
        r.bottomRight.translate(4, 0),
        line(highlight, 1.2),
      );
      final inner = RRect.fromRectAndRadius(
        r.deflate(13),
        const Radius.circular(3),
      );
      canvas.drawRRect(inner, Paint()..color = const Color(0x12FFFFFF));
      canvas.drawRRect(inner, line(highlight, 1.4));
      canvas.drawRRect(
        inner.shift(const Offset(1.5, 1.5)),
        line(groove.withValues(alpha: 0.45), 1.4),
      );
    }

    // Çerçeve: dış kenar kalın, iç kenar (iki kanadın birleştiği yer) ince
    final frame = Paint()..color = groove;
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
      Paint()..color = groove,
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
      old.left != left ||
      old.groove != groove ||
      old.highlight != highlight ||
      old.shade != shade;
}
