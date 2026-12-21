import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dijital_dolap/data/app_refresh.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  ApiException(this.statusCode, this.message);
  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const _tokenKey = 'auth_token';
  static const _refreshKey = 'refresh_token';
  static const _expiryKey = 'auth_token_expiry';

  /// Kısa ömürlü erişim anahtarı (her istekte gönderilir, ~1 saat geçerli).
  String? _token;

  /// Uzun ömürlü yenileme anahtarı: erişim anahtarının süresi dolunca
  /// kullanıcıya hissettirmeden yenisini almak için kullanılır.
  String? _refreshToken;

  /// Erişim anahtarının bitiş zamanı (biliniyorsa).
  DateTime? _accessExpiry;

  /// Aynı anda birden çok istek 401 alırsa tek bir yenileme yapılsın diye.
  Future<bool?>? _refreshing;

  /// Testlerde sahte sunucu vermek için.
  http.Client _http = http.Client();
  @visibleForTesting
  set httpClient(http.Client client) => _http = client;

  /// Oturum gerçekten bittiğinde (yenileme anahtarı da geçersiz) çağrılır.
  void Function()? onUnauthorized;

  /// Derleme sırasında verilen sunucu adresi, örn:
  /// `flutter build appbundle --dart-define=API_BASE_URL=https://api.ornek.com`
  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  /// Sunucu adresi. API_BASE_URL verilmişse o kullanılır (sondaki `/` atılır);
  /// verilmemişse geliştirme için yerel adres (Android emülatörü 10.0.2.2).
  static String get baseUrl {
    final override = _serverOverride;
    if (override != null && override.isNotEmpty) return override;
    if (_configuredBaseUrl.isNotEmpty) {
      return _configuredBaseUrl.endsWith('/')
          ? _configuredBaseUrl.substring(0, _configuredBaseUrl.length - 1)
          : _configuredBaseUrl;
    }
    if (kIsWeb) return 'http://127.0.0.1:8000';
    if (Platform.isAndroid) return 'http://10.0.2.2:8000';
    if (Platform.isIOS) return 'http://127.0.0.1:8000';
    return 'http://127.0.0.1:8000';
  }

  // ---------- Sunucu adresi (uygulama içinden) ----------

  static const _serverKey = 'server_url';

  /// Giriş ekranından girilen adres. Telefonda test ederken bilgisayarın
  /// Wi-Fi IP'si değişirse APK'yı yeniden derlemeden adresi değiştirmeye yarar.
  static String? _serverOverride;

  /// Kullanıcının girdiği adresi temizler: boşlukları ve sondaki `/` işaretini
  /// atar, şema yoksa `http://` ekler. Geçersizse null döner.
  static String? normalizeServerUrl(String raw) {
    var v = raw.trim();
    if (v.isEmpty) return null;
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    final uri = Uri.tryParse(v);
    if (uri == null || uri.host.isEmpty) return null;
    return v;
  }

  /// Adresi kaydeder; null ya da boş verilirse derlemedeki adrese döner.
  Future<void> setServerUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    if (url == null || url.isEmpty) {
      _serverOverride = null;
      await prefs.remove(_serverKey);
    } else {
      _serverOverride = url;
      await prefs.setString(_serverKey, url);
    }
  }

  // ---------- Token yönetimi ----------

  Future<void> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    _refreshToken = prefs.getString(_refreshKey);
    final expiry = prefs.getInt(_expiryKey);
    _accessExpiry =
        expiry == null ? null : DateTime.fromMillisecondsSinceEpoch(expiry);
    _serverOverride = prefs.getString(_serverKey);
  }

  /// Giriş/yenileme cevabındaki anahtarları kaydeder:
  /// `{access_token, refresh_token, expires_in}`.
  Future<void> saveSession(Map<String, dynamic> res) async {
    _token = res['access_token'] as String;
    final refresh = res['refresh_token'];
    if (refresh is String && refresh.isNotEmpty) _refreshToken = refresh;
    final expiresIn = res['expires_in'];
    _accessExpiry = expiresIn is num
        ? DateTime.now().add(Duration(seconds: expiresIn.toInt()))
        : null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, _token!);
    if (_refreshToken != null) {
      await prefs.setString(_refreshKey, _refreshToken!);
    }
    if (_accessExpiry != null) {
      await prefs.setInt(_expiryKey, _accessExpiry!.millisecondsSinceEpoch);
    } else {
      await prefs.remove(_expiryKey);
    }
  }

  Future<void> clearToken() async {
    _token = null;
    _refreshToken = null;
    _accessExpiry = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_refreshKey);
    await prefs.remove(_expiryKey);
  }

  bool get hasToken => _token != null && _token!.isNotEmpty;

  @visibleForTesting
  String? get refreshToken => _refreshToken;

  /// Erişim anahtarının süresi bitmek üzere mi? (1 dk pay bırakılır; böylece
  /// büyük fotoğraf yüklemeleri yarıda 401 alıp baştan gönderilmez.)
  bool get _accessExpiringSoon =>
      _accessExpiry != null &&
      DateTime.now().isAfter(_accessExpiry!.subtract(const Duration(minutes: 1)));

  /// Yenileme anahtarıyla yeni anahtar alır.
  /// true: yenilendi; false: oturum bitti (anahtarlar silindi);
  /// null: sunucuya ulaşılamadı (oturum korunur, sonra tekrar denenir).
  Future<bool?> _refreshSession() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool?> _doRefresh() async {
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final res = await _http
          .post(
            Uri.parse('$baseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refresh}),
          )
          .timeout(requestTimeout);
      if (res.statusCode == 200) {
        await saveSession(Map<String, dynamic>.from(
            jsonDecode(utf8.decode(res.bodyBytes)) as Map));
        return true;
      }
      if (res.statusCode == 401 || res.statusCode == 400) {
        await clearToken();
        return false;
      }
      return null; // 5xx vb.: geçici sunucu sorunu
    } catch (_) {
      return null; // ağ hatası / zaman aşımı
    }
  }

  /// Bu cihazın oturumunu sunucuda da kapatır (yenileme anahtarını iptal
  /// eder). Sunucuya ulaşılamasa da sorun değil; yerel çıkış yine yapılır.
  Future<void> revokeSession() async {
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return;
    try {
      await _http
          .post(
            Uri.parse('$baseUrl/auth/logout'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refresh}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // ---------- Header yardımcıları ----------

  Map<String, String> _headers({bool json = true}) {
    return {
      if (json) 'Content-Type': 'application/json',
      if (hasToken) 'Authorization': 'Bearer $_token',
    };
  }

  // ---------- HTTP metotları ----------

  /// Normal isteklerde sunucunun cevap vermesi için beklenen en uzun süre.
  static const requestTimeout = Duration(seconds: 20);

  /// Fotoğraf analizi (arka plan kaldırma + CLIP) CPU'da, özellikle sunucu
  /// yeni açıldığında modeller yüklenirken uzun sürebilir.
  static const uploadTimeout = Duration(seconds: 120);

  /// Ağ hatalarını tek noktada yakalar: bağlantı yoksa ApiException(0).
  /// Sunucu belirtilen sürede cevap vermezse istek kesilir; aksi halde
  /// adres yanlışken ekran dakikalarca yükleniyor durumda kalıyordu.
  Future<dynamic> _run(
    Future<dynamic> Function() body, {
    Duration timeout = requestTimeout,
  }) async {
    try {
      return await body().timeout(timeout);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        0,
        'Sunucu cevap vermedi. Sunucunun açık olduğundan ve adresin '
        'doğru olduğundan emin olup tekrar dene.',
      );
    } catch (_) {
      throw ApiException(
        0,
        'İnternet bağlantısı yok gibi görünüyor. Tekrar deneyebilirsin.',
      );
    }
  }

  /// İsteği gönderir; erişim anahtarının süresi dolmuşsa (veya dolmak
  /// üzereyse) önce sessizce yeniler ve isteği bir kez daha dener.
  /// [send] her çağrıda isteği baştan kurmalı (başlıklar güncel olsun diye).
  Future<dynamic> _send(Future<http.Response> Function() send) async {
    if (hasToken && _refreshToken != null && _accessExpiringSoon) {
      final ok = await _refreshSession();
      if (ok == false) _sessionEnded();
      // null (ağ hatası): eldeki anahtarla denemeye devam.
    }
    final sentWith = _token;
    var res = await send();
    if (res.statusCode == 401 && sentWith != null) {
      if (_token != null && _token != sentWith) {
        // Bu istek yoldayken başka bir istek anahtarı yeniledi.
        res = await send();
      } else {
        final ok = await _refreshSession();
        if (ok == null) {
          throw ApiException(
            0,
            'Sunucuya ulaşılamadı. Bağlantını kontrol edip tekrar dene.',
          );
        }
        if (ok) res = await send();
      }
    }
    return _handle(res, authed: sentWith != null);
  }

  void _sessionEnded() {
    onUnauthorized?.call();
    throw ApiException(401, 'Oturumun sona erdi. Lütfen tekrar giriş yap.');
  }

  Future<dynamic> get(String path) =>
      _run(() => _send(() => _http.get(
            Uri.parse('$baseUrl$path'),
            headers: _headers(json: false),
          )));

  /// Başarılı yazma isteğinden sonra sayfaların yenilenmesi için sinyal.
  Future<dynamic> _notify(String method, String path, Future<dynamic> f) async {
    final result = await f;
    AppRefresh.afterRequest(method, path);
    return result;
  }

  Future<dynamic> post(String path, {Map<String, dynamic>? body}) =>
      _notify('POST', path, _run(() => _send(() => _http.post(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: body == null ? null : jsonEncode(body),
          ))));

  /// Form-data (login endpoint'i OAuth2PasswordRequestForm istiyor)
  Future<dynamic> postForm(String path, Map<String, String> fields) =>
      _run(() => _send(() => _http.post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              if (hasToken) 'Authorization': 'Bearer $_token',
            },
            body: fields,
          )));

  Future<dynamic> patch(String path, Map<String, dynamic> body) =>
      _notify('PATCH', path, _run(() => _send(() => _http.patch(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: jsonEncode(body),
          ))));

  Future<dynamic> put(String path, {Map<String, dynamic>? body}) =>
      _notify('PUT', path, _run(() => _send(() => _http.put(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: body == null ? null : jsonEncode(body),
          ))));

  Future<dynamic> delete(String path) =>
      _notify('DELETE', path, _run(() => _send(() => _http.delete(
            Uri.parse('$baseUrl$path'),
            headers: _headers(json: false),
          ))));

  /// Multipart dosya yükleme (fotoğraf için)
  Future<dynamic> uploadFile(
    String path,
    String fieldName,
    List<int> fileBytes,
    String filename,
  ) =>
      _notify('POST', path, _run(() => _send(() async {
        final uri = Uri.parse('$baseUrl$path');
        final request = http.MultipartRequest('POST', uri);

        if (hasToken) {
          request.headers['Authorization'] = 'Bearer $_token';
        }

        request.files.add(http.MultipartFile.fromBytes(
          fieldName,
          fileBytes,
          filename: filename,
        ));

        final streamed = await _http.send(request);
        return http.Response.fromStream(streamed);
      }), timeout: uploadTimeout));

  // ---------- Response handler ----------

  dynamic _handle(http.Response res, {bool authed = false}) {
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (res.body.isEmpty) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    }

    // Yenilemeye rağmen yetkisiz: oturum bitmiş, kapat (giriş isteğinde
    // token yoktur; orada 401 "şifre hatalı" demektir).
    if (res.statusCode == 401 && authed) {
      onUnauthorized?.call();
    }

    String detail = 'Bilinmeyen hata';
    try {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is Map && body['detail'] != null) {
        detail = body['detail'].toString();
      }
    } catch (_) {
      detail = res.body;
    }
    throw ApiException(res.statusCode, detail);
  }
}