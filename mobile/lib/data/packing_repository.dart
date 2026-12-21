import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/packing.dart';

class PackingRepository {
  final _api = ApiClient.instance;

  /// "3 gün İstanbul" gibi bir girişten valiz listesi (hiçbir şey kaydedilmez).
  Future<PackingPlan> plan(
    String text, {
    DateTime? startDate,
    int? days,
    double? latitude,
    double? longitude,
  }) async {
    String? iso(DateTime? d) => d == null
        ? null
        : '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
    final res = await _api.post('/packing/plan', body: {
      'text': text,
      'start_date': ?iso(startDate),
      'days': ?days,
      'lat': ?latitude,
      'lon': ?longitude,
    });
    return PackingPlan.fromJson(res as Map<String, dynamic>);
  }
}
