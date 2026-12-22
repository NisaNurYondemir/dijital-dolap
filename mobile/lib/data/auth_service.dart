import 'package:dijital_dolap/data/api_client.dart';

class AuthService {
  final _api = ApiClient.instance;

  /// Giriş yap → erişim + yenileme anahtarını kaydet
  Future<void> login({
    required String email,
    required String password,
  }) async {
    final res = await _api.postForm('/auth/login', {
      'username': email, // backend email bekliyor
      'password': password,
    });
    await _api.saveSession(Map<String, dynamic>.from(res as Map));
  }

  /// Kayıt ol → kullanıcı oluştur (token dönmüyor).
  /// Dönen haritada `verification_required` true ise e-postaya kod gitmiştir.
  Future<Map<String, dynamic>> register({
    required String email,
    required String username,
    required String password,
  }) async {
    final res = await _api.post('/auth/register', body: {
      'email': email,
      'username': username,
      'password': password,
    });
    return Map<String, dynamic>.from(res as Map);
  }

  /// Kayıtta gelen 6 haneli kodu doğrular; başarılıysa oturum açılır.
  Future<void> verifyEmail({required String email, required String code}) async {
    final res = await _api.post('/auth/verify-email', body: {
      'email': email,
      'code': code,
    });
    await _api.saveSession(Map<String, dynamic>.from(res as Map));
  }

  Future<void> resendVerification(String email) async {
    await _api.post('/auth/resend-verification', body: {'email': email});
  }

  /// Şifremi unuttum: kayıtlıysa e-postaya sıfırlama kodu gider.
  Future<void> forgotPassword(String email) async {
    await _api.post('/auth/forgot-password', body: {'email': email});
  }

  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await _api.post('/auth/reset-password', body: {
      'email': email,
      'code': code,
      'new_password': newPassword,
    });
  }

  /// Kullanıcı adını değiştirir (şifre onayı ister); güncel kullanıcıyı döner.
  Future<Map<String, dynamic>> changeUsername({
    required String newUsername,
    required String password,
  }) async {
    final res = await _api.post('/auth/change-username', body: {
      'new_username': newUsername,
      'password': password,
    });
    return Map<String, dynamic>.from(res as Map);
  }

  /// Profil fotoğrafı yükler; güncel kullanıcıyı döner.
  Future<Map<String, dynamic>> uploadAvatar(List<int> bytes, String filename) async {
    final res = await _api.uploadFile('/auth/me/avatar', 'file', bytes, filename);
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> deleteAvatar() async {
    final res = await _api.delete('/auth/me/avatar');
    return Map<String, dynamic>.from(res as Map);
  }

  /// Şifre değiştir
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final res = await _api.post('/auth/change-password', body: {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
    // Şifre değişince sunucu diğer cihazların oturumunu kapatır ve bu cihaza
    // yeni anahtarlar verir; onları kaydet ki oturum açık kalsın.
    if (res is Map && res['access_token'] is String) {
      await _api.saveSession(Map<String, dynamic>.from(res));
    }
  }

  /// Mevcut kullanıcı bilgisi
  Future<Map<String, dynamic>> me() async {
    final res = await _api.get('/auth/me');
    return Map<String, dynamic>.from(res);
  }

  /// Hesabı, dolabı ve fotoğrafları sunucudan kalıcı olarak siler.
  Future<void> deleteAccount(String password) async {
    await _api.post('/auth/delete-account', body: {'password': password});
    await _api.clearToken();
  }

  /// Çıkış: bu cihazın oturumunu sunucuda da kapatır.
  Future<void> logout() async {
    await _api.revokeSession();
    await _api.clearToken();
  }

  /// Tüm cihazlardan çıkış (bu cihaz dahil).
  Future<void> logoutAllDevices() async {
    await _api.post('/auth/logout-all');
    await _api.clearToken();
  }
}