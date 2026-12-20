import 'package:dijital_dolap/data/api_client.dart';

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

  /// Tesettür ayarı: açıksa öneriler her kombine bir şal ekler.
  Future<bool> getTesettur() async {
    final res = await _api.get('/settings/tesettur') as Map<String, dynamic>;
    return res['enabled'] as bool? ?? false;
  }

  Future<bool> setTesettur(bool enabled) async {
    final res = await _api.put('/settings/tesettur', body: {'enabled': enabled})
        as Map<String, dynamic>;
    return res['enabled'] as bool? ?? false;
  }
}
