import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/wear_entry.dart';

class WearRepository {
  final _api = ApiClient.instance;

  Future<List<WearEntry>> getAll({int limit = 100}) async {
    final res = await _api.get('/wear/?limit=$limit');
    if (res is! List) return [];
    return res
        .map((e) => WearEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<WearEntry> log({
    int? outfitId,
    List<int>? clothingIds,
    int? rating,
    int? comfort,
    String? occasion,
    int? occasionGroupId,
    String? note,
  }) async {
    final ids =
        (clothingIds != null && clothingIds.isNotEmpty) ? clothingIds : null;
    final res = await _api.post('/wear/', body: {
      'outfit_id': ?outfitId,
      'clothing_ids': ?ids,
      'rating': ?rating,
      'comfort': ?comfort,
      'occasion': ?occasion,
      'occasion_group_id': ?occasionGroupId,
      'note': ?note,
    });
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  Future<WearEntry> update(
    int id, {
    int? rating,
    int? comfort,
    String? occasion,
    int? occasionGroupId,
    String? note,
  }) async {
    final res = await _api.patch('/wear/$id', {
      'rating': ?rating,
      'comfort': ?comfort,
      'occasion': ?occasion,
      'occasion_group_id': ?occasionGroupId,
      'note': ?note,
    });
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  /// Kaydın ayrıntısı: parçalar, uyum puanları ve modelin yorumları.
  Future<WearDetail> getDetail(int id) async {
    final res = await _api.get('/wear/$id/detail');
    return WearDetail.fromJson(res as Map<String, dynamic>);
  }

  /// Giyilmiş kombine dolaptan parça ekler (sonradan eklendi işaretli).
  Future<WearEntry> addItems(int id, List<int> clothingIds) async {
    final res = await _api.post('/wear/$id/items',
        body: {'clothing_ids': clothingIds});
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  /// Kayıttan bir parçayı çıkarır (en az bir parça kalır).
  Future<WearEntry> removeItem(int id, int clothingId) async {
    final res = await _api.delete('/wear/$id/items/$clothingId');
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  /// Kombinin giyilmiş hâlinin fotoğrafını yükler (eskisinin yerine geçer).
  Future<WearEntry> uploadPhoto(
      int id, List<int> bytes, String filename) async {
    final res = await _api.uploadFile('/wear/$id/photo', 'file', bytes, filename);
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  Future<WearEntry> deletePhoto(int id) async {
    final res = await _api.delete('/wear/$id/photo');
    return WearEntry.fromJson(res as Map<String, dynamic>);
  }

  Future<void> delete(int id) async {
    await _api.delete('/wear/$id');
  }
}
