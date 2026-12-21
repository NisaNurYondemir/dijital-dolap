import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Android'de alttaki sistem gezinme çubuğunu (geri, ana ekran, menü)
/// gizler; üstteki durum çubuğu (saat, pil) görünür kalır.
///
/// Kullanıcı ekranın altından yukarı kaydırınca çubuk geri gelir ve birkaç
/// saniye sonra yeniden gizlenir. Çubuk göründüğü sürece içerik
/// [BottomSafeArea] sayesinde çubuğun üstünde kalır, yani hiçbir düğme ya da
/// yazı çubuğun altında kalmaz.
class SystemBars {
  static Timer? _rehide;

  static Future<void> hideNavigationBar() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _apply();
    SystemChrome.setSystemUIChangeCallback((visible) async {
      _rehide?.cancel();
      if (visible) {
        _rehide = Timer(const Duration(seconds: 3), _apply);
      }
    });
  }

  static Future<void> _apply() => SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: const [SystemUiOverlay.top],
      );
}

/// Bütün sayfaları sistem gezinme çubuğunun üstünde tutar.
///
/// Android 15 ve sonrasında uygulamalar ekranın en altına kadar çizilir;
/// bu sarmalayıcı olmadan alttaki düğmeler ve listelerin son satırları
/// gezinme çubuğunun altında kalıyordu. Üst kenar AppBar'lar tarafından
/// zaten korunduğu için yalnızca alt ve yan kenarlar boşaltılır.
class BottomSafeArea extends StatelessWidget {
  const BottomSafeArea({super.key, required this.child, required this.color});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: color,
      child: SafeArea(top: false, child: child),
    );
  }
}
