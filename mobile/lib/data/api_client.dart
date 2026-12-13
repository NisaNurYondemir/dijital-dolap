import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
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
  String? _token;

  /// 401 alındığında çağrılır (token süresi dolmuşsa oturumu kapatmak için).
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
    _serverOverride = prefs.getString(_serverKey);
  }

  Future<void> saveToken(String token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  Future<void> clearToken() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  bool get hasToken => _token != null && _token!.isNotEmpty;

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

  Future<dynamic> get(String path) =>
      _run(() async => _handle(await http.get(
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
      _notify('POST', path, _run(() async => _handle(await http.post(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: body == null ? null : jsonEncode(body),
          ))));

  /// Form-data (login endpoint'i OAuth2PasswordRequestForm istiyor)
  Future<dynamic> postForm(String path, Map<String, String> fields) =>
      _run(() async => _handle(await http.post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              if (hasToken) 'Authorization': 'Bearer $_token',
            },
            body: fields,
          )));

  Future<dynamic> patch(String path, Map<String, dynamic> body) =>
      _notify('PATCH', path, _run(() async => _handle(await http.patch(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: jsonEncode(body),
          ))));

  Future<dynamic> put(String path, {Map<String, dynamic>? body}) =>
      _notify('PUT', path, _run(() async => _handle(await http.put(
            Uri.parse('$baseUrl$path'),
            headers: _headers(),
            body: body == null ? null : jsonEncode(body),
          ))));

  Future<dynamic> delete(String path) =>
      _notify('DELETE', path, _run(() async => _handle(await http.delete(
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
      _notify('POST', path, _run(() async {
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

        final streamed = await request.send();
        final res = await http.Response.fromStream(streamed);
        return _handle(res);
      }, timeout: uploadTimeout));

  // ---------- Response handler ----------

  dynamic _handle(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (res.body.isEmpty) return null;
      return jsonDecode(utf8.decode(res.bodyBytes));
    }

    // Token geçersiz/süresi dolmuş: oturumu kapat (giriş isteğinde token yoktur).
    if (res.statusCode == 401 && hasToken) {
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