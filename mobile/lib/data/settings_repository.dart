import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/preferences.dart';

/// Gönüllü veri paylaşımı izninin durumu.
class DataSharingStatus {
  final bool enabled;
  final bool decided; // kullanıcı daha önce bir seçim yaptı mı
  final int sharedCount;
  final int deletedCount;

  const DataSharingStatus({
    required this.enabled,
    required this.decided,
    this.sharedCount = 0,
    this.deletedCount = 0,
  });

  factory DataSharingStatus.fromJson(Map<String, dynamic> json) {
    return DataSharingStatus(
      enabled: json['enabled'] as bool? ?? false,
      decided: json['decided'] as bool? ?? false,
      sharedCount: json['shared_count'] as int? ?? 0,
      deletedCount: json['deleted_count'] as int? ?? 0,
    );
  }
}

class SettingsRepository {
  final _api = ApiClient.instance;

  Future<DataSharingStatus> getDataSharing() async {
    final res = await _api.get('/settings/data-sharing');
    return DataSharingStatus.fromJson(res as Map<String, dynamic>);
  }

  Future<DataSharingStatus> setDataSharing(bool enabled) async {
    final res = await _api.put('/settings/data-sharing', body: {'enabled': enabled});
    return DataSharingStatus.fromJson(res as Map<String, dynamic>);
  }

  Future<UserPreferences> getPreferences() async {
    final res = await _api.get('/settings/preferences');
    return UserPreferences.fromJson(res as Map<String, dynamic>);
  }

  /// Tercihleri kaydeder. [completeOnboarding] tanıtım akışını kapatır
  /// ("Şimdilik geç" de aynı şekilde kapatır).
  Future<UserPreferences> savePreferences(
    UserPreferences prefs, {
    bool completeOnboarding = false,
  }) async {
    final res = await _api.put('/settings/preferences', body: {
      ...prefs.toJson(),
      'complete_onboarding': completeOnboarding,
    });
    return UserPreferences.fromJson(res as Map<String, dynamic>);
  }

  /// Hiçbir tercih değiştirmeden tanıtım akışını kapatır.
  Future<void> skipOnboarding() async {
    await _api.put('/settings/preferences', body: {'complete_onboarding': true});
  }
}
