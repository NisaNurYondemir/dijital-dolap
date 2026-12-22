import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'package:dijital_dolap/theme/app_palette.dart';

/// Temanın ahşap dokusunu [child] arkasına serer.
///
/// Doku yüklenene kadar aynı tonda düz zemin görünür; böylece açılışta ve
/// tema değişince beyaz parlama olmaz.
class WoodBackground extends StatelessWidget {
  const WoodBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: ColoredBox(
              color: colors.background,
              child: ExcludeSemantics(
                child: Image.asset(
                  colors.woodAsset,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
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
