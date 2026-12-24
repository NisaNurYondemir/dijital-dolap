import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/auth_service.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthProvider extends ChangeNotifier {
  final _service = AuthService();

  AuthStatus _status = AuthStatus.unknown;
  Map<String, dynamic>? _user;
  bool _loading = false;
  String? _error;

  /// Giriş/kayıt sonrası e-posta doğrulaması bekleniyorsa o adres.
  /// Giriş ekranı bunu görünce kod ekranını açar.
  String? _pendingVerificationEmail;
  String? get pendingVerificationEmail => _pendingVerificationEmail;

  AuthStatus get status => _status;
  Map<String, dynamic>? get user => _user;
  bool get loading => _loading;
  String? get error => _error;

  /// Uygulama açılışında çağrılır: token var mı?
  Future<void> bootstrap() async {
    await ApiClient.instance.loadToken();
    if (ApiClient.instance.hasToken) {
      try {
        _user = await _service.me();
        _status = AuthStatus.authenticated;
      } on ApiException catch (e) {
        if (e.statusCode == 401) {
          // Token gerçekten geçersiz: oturumu kapat.
          await ApiClient.instance.clearToken();
          _status = AuthStatus.unauthenticated;
        } else {
          // Sunucuya ulaşılamadı (kapalı, Wi-Fi, IP değişti...): oturumu
          // KAPATMA. Ekranlar bağlantı gelince veriyi yeniden yükler.
          _status = AuthStatus.authenticated;
          _retryMeLater();
        }
      } catch (_) {
        _status = AuthStatus.authenticated;
        _retryMeLater();
      }
    } else {
      _status = AuthStatus.unauthenticated;
    }
    notifyListeners();
  }

  /// Açılışta sunucuya ulaşılamadıysa kullanıcı bilgisini arada bir yeniden
  /// dener (profil ekranı adı/fotoğrafı göstersin diye).
  void _retryMeLater([int attempt = 0]) {
    if (attempt >= 20) return;
    Future.delayed(Duration(seconds: 15 + attempt * 15), () async {
      if (_status != AuthStatus.authenticated || _user != null) return;
      try {
        _user = await _service.me();
        notifyListeners();
      } catch (_) {
        _retryMeLater(attempt + 1);
      }
    });
  }

  Future<bool> login(String email, String password) async {
    _loading = true;
    _error = null;
    _pendingVerificationEmail = null;
    notifyListeners();
    try {
      await _service.login(email: email, password: password);
      _user = await _service.me();
      _status = AuthStatus.authenticated;
      return true;
    } on ApiException catch (e) {
      // 403: şifre doğru ama e-posta doğrulanmamış (sunucu yeni kod yolladı).
      if (e.statusCode == 403) _pendingVerificationEmail = email;
      _error = e.message;
      return false;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> register(String email, String username, String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    _pendingVerificationEmail = null;
    try {
      final res = await _service.register(
        email: email,
        username: username,
        password: password,
      );
      if (res['verification_required'] == true) {
        // Kod e-postaya gitti; giriş, kod doğrulanınca yapılır.
        _pendingVerificationEmail = email;
        return false;
      }
      // Doğrulama kapalıysa → otomatik login
      return await login(email, password);
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await _service.logout();
    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  /// Tüm cihazlardaki oturumları kapatır. Başarılıysa null, değilse hata metni.
  Future<String?> logoutAllDevices() async {
    final error = await _guard(_service.logoutAllDevices);
    if (error == null) {
      _user = null;
      _status = AuthStatus.unauthenticated;
      notifyListeners();
    }
    return error;
  }

  /// Hesabı kalıcı olarak siler. Başarılıysa null, değilse hata metni.
  Future<String?> deleteAccount(String password) async {
    final error = await _guard(() => _service.deleteAccount(password));
    if (error == null) {
      _user = null;
      _status = AuthStatus.unauthenticated;
      notifyListeners();
    }
    return error;
  }

  Future<String?> changePassword({
  required String currentPassword,
  required String newPassword,
}) async {
  _loading = true;
  _error = null;
  notifyListeners();
  try {
    await _service.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    return null; // başarılı, hata yok
  } on ApiException catch (e) {
    return e.message;
  } catch (e) {
    return 'Bağlantı hatası: $e';
  } finally {
    _loading = false;
    notifyListeners();
  }
}

  /// Hata yoksa null, varsa Türkçe hata metni döndüren ortak sarmalayıcı.
  Future<String?> _guard(Future<void> Function() body) async {
    _loading = true;
    notifyListeners();
    try {
      await body();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return 'Bağlantı hatası: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Kodu doğrular; başarılıysa oturum açılır ve ana sayfaya geçilir.
  Future<String?> verifyEmail(String email, String code) => _guard(() async {
        await _service.verifyEmail(email: email, code: code);
        _user = await _service.me();
        _pendingVerificationEmail = null;
        _status = AuthStatus.authenticated;
      });

  Future<String?> resendVerification(String email) =>
      _guard(() => _service.resendVerification(email));

  Future<String?> forgotPassword(String email) =>
      _guard(() => _service.forgotPassword(email));

  Future<String?> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) =>
      _guard(() => _service.resetPassword(
            email: email,
            code: code,
            newPassword: newPassword,
          ));

  Future<String?> changeUsername({
    required String newUsername,
    required String password,
  }) =>
      _guard(() async {
        _user = await _service.changeUsername(
          newUsername: newUsername,
          password: password,
        );
      });

  Future<String?> uploadAvatar(List<int> bytes, String filename) =>
      _guard(() async {
        _user = await _service.uploadAvatar(bytes, filename);
      });

  Future<String?> deleteAvatar() => _guard(() async {
        _user = await _service.deleteAvatar();
      });

  /// Kayıt sonrası tanıtım akışı gösterilmeli mi? (Sunucu "onboarded"
  /// göndermiyorsa, ör. eski sunucu, gösterilmez.)
  bool get needsOnboarding => _user != null && _user!['onboarded'] == false;

  /// Tanıtım akışı bitince/atlanınca çağrılır; ana ekrana geçilir.
  void markOnboarded({bool? hijab}) {
    if (_user == null) return;
    _user = {
      ..._user!,
      'onboarded': true,
      'hijab': ?hijab,
    };
    notifyListeners();
  }
}
