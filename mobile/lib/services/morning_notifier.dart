import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dijital_dolap/data/api_client.dart';

/// Sabah bildirimi: "Günaydın! Bugün 4°C — Sana şu kombini önerdim: ...".
///
/// Kullanıcının seçtiği saatte (varsayılan 07:30) Android alarmı arka planda
/// uyanır, sunucudan bugünün önerisini (GET /outfits/morning) alır ve yerel
/// bildirim gösterir; sonra ertesi sabahın alarmını kurar. Alarm "inexact"
/// kurulur: özel izin istemez, Android pil tasarrufu için birkaç dakika
/// kaydırabilir. Sunucuya ulaşılamazsa genel bir hatırlatma gösterilir.
class MorningNotifier {
  MorningNotifier._();

  static const alarmId = 7301;
  static const _channelId = 'sabah_onerisi';
  static const _channelName = 'Sabah kombin önerisi';

  static const enabledKey = 'morning_enabled';
  static const hourKey = 'morning_hour';
  static const minuteKey = 'morning_minute';
  static const latKey = 'morning_lat';
  static const lonKey = 'morning_lon';
  static const cityKey = 'morning_city';
  static const lastShownKey = 'morning_last_shown';

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Uygulama açılışında (main) bir kez çağrılır.
  static Future<void> init() async {
    if (!supported) return;
    try {
      await AndroidAlarmManager.initialize();
      await _initPlugin();
    } catch (_) {
      // Bildirim kurulamasa da uygulama açılmalı.
    }
  }

  static Future<void> _initPlugin() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  // ---------- Ayarlar ----------

  static Future<MorningSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return MorningSettings(
      enabled: p.getBool(enabledKey) ?? false,
      hour: p.getInt(hourKey) ?? 7,
      minute: p.getInt(minuteKey) ?? 30,
      city: p.getString(cityKey),
    );
  }

  /// Hava durumu için son seçilen şehir/konum (öneri ekranında seçilen).
  static Future<void> rememberLocation(
      double latitude, double longitude, String? city) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(latKey, latitude);
      await p.setDouble(lonKey, longitude);
      if (city != null && city.isNotEmpty) {
        await p.setString(cityKey, city);
      } else {
        await p.remove(cityKey);
      }
    } catch (_) {
      // Kaydedilemezse bildirim hava bilgisi olmadan gider.
    }
  }

  /// Bildirimi açar/kapatır ya da saatini değiştirir. Açarken bildirim
  /// izni istenir; izin verilmezse false döner ve ayar kapalı kalır.
  static Future<bool> configure({
    required bool enabled,
    required int hour,
    required int minute,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(hourKey, hour);
    await p.setInt(minuteKey, minute);
    if (!supported) return false;
    if (!enabled) {
      await p.setBool(enabledKey, false);
      await AndroidAlarmManager.cancel(alarmId);
      return true;
    }
    await _initPlugin();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await android?.requestNotificationsPermission() ?? true;
    if (!granted) {
      await p.setBool(enabledKey, false);
      return false;
    }
    await p.setBool(enabledKey, true);
    await _scheduleNext(p);
    return true;
  }

  @visibleForTesting
  static DateTime nextRun(DateTime now, int hour, int minute) {
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    return next;
  }

  static Future<void> _scheduleNext(SharedPreferences p) async {
    final at = nextRun(
      DateTime.now(),
      p.getInt(hourKey) ?? 7,
      p.getInt(minuteKey) ?? 30,
    );
    await AndroidAlarmManager.oneShotAt(
      at,
      alarmId,
      morningAlarmCallback,
      allowWhileIdle: true,
      exact: false,
      wakeup: true,
      rescheduleOnReboot: true,
    );
  }

  // ---------- Bildirim ----------

  /// Bugünün önerisini sunucudan alıp bildirim olarak gösterir.
  /// "Şimdi dene" düğmesi ve sabah alarmı bunu çağırır.
  static Future<void> showNow() async {
    await _initPlugin();
    final p = await SharedPreferences.getInstance();
    var title = 'Günaydın!';
    var body = 'Bugünün kombin önerisi hazır. Görmek için dokun.';
    try {
      final api = ApiClient.instance;
      if (!api.hasToken) await api.loadToken();
      if (api.hasToken) {
        final lat = p.getDouble(latKey);
        final lon = p.getDouble(lonKey);
        final city = p.getString(cityKey);
        final params = <String>[
          if (lat != null) 'lat=$lat',
          if (lon != null) 'lon=$lon',
          if (city != null) 'city=${Uri.encodeComponent(city)}',
        ];
        final res = await api.get(
          params.isEmpty ? '/outfits/morning' : '/outfits/morning?${params.join('&')}',
        );
        if (res is Map) {
          title = res['title']?.toString() ?? title;
          body = res['body']?.toString() ?? body;
        }
      }
    } catch (_) {
      // Sunucuya ulaşılamadı: genel hatırlatma gösterilir.
    }
    await _plugin.show(
      id: alarmId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Her sabah havaya göre kombin önerisi',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }
}

class MorningSettings {
  final bool enabled;
  final int hour;
  final int minute;
  final String? city;
  const MorningSettings({
    required this.enabled,
    required this.hour,
    required this.minute,
    this.city,
  });

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

/// Alarm arka planda (ayrı isolate) bu fonksiyonu çalıştırır.
@pragma('vm:entry-point')
Future<void> morningAlarmCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool(MorningNotifier.enabledKey) ?? false)) return;
  // Önce yarının alarmı: bildirim başarısız olsa da zincir kopmasın.
  try {
    await MorningNotifier._scheduleNext(p);
  } catch (_) {}
  final now = DateTime.now();
  final today = '${now.year}-${now.month}-${now.day}';
  if (p.getString(MorningNotifier.lastShownKey) == today) return;
  await MorningNotifier.showNow();
  await p.setString(MorningNotifier.lastShownKey, today);
}
