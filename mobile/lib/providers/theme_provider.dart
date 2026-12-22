import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulamanın açık/koyu görünüm seçimi.
///
/// Varsayılan [ThemeMode.system]: telefon koyu moddaysa uygulama da koyu
/// açılır. Profil ekranından açık ya da koyu sabitlenebilir; seçim telefonda
/// saklanır ve hesaptan bağımsızdır.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider([this._mode = ThemeMode.system]);

  static const _key = 'theme_mode';

  ThemeMode _mode;
  ThemeMode get mode => _mode;

  /// Kayıtlı seçimi okur. İlk karede yanlış tema görünmesin diye uygulama
  /// çizilmeden önce çağrılır.
  static Future<ThemeMode> loadMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      return ThemeMode.values.firstWhere(
        (m) => m.name == saved,
        orElse: () => ThemeMode.system,
      );
    } catch (_) {
      return ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }
}
