import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/outfit_extras.dart';
import 'package:dijital_dolap/models/outfit_score.dart';
import 'package:dijital_dolap/models/wear_entry.dart';

class OutfitRepository {
  final _api = ApiClient.instance;

  Future<List<Outfit>> getAll({int? occasionId}) async {
    final path = occasionId != null
        ? '/outfits/?occasion_id=$occasionId'
        : '/outfits/';
    final res = await _api.get(path);
    if (res is! List) return [];
    return res.map((e) => Outfit.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Bir parçanın yer aldığı en yüksek puanlı kombinler (kaydedilmez).
  Future<List<Outfit>> withItem(int clothingId, {int limit = 3}) async {
    final res = await _api.get('/outfits/with-item/$clothingId?limit=$limit');
    if (res is! List) return [];
    return res
        .map((e) => Outfit.fromSuggestion(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<Outfit>> getSuggestions({
    int? occasionId,
    double? latitude,
    double? longitude,
    String? city,
    int offset = 0,
    int day = 0, // 0 bugün, 1 yarın
  }) async {
    final params = <String>[
      if (offset > 0) 'offset=$offset',
      if (day > 0) 'day=$day',
      if (occasionId != null) 'occasion_id=$occasionId',
      if (latitude != null) 'lat=$latitude',
      if (longitude != null) 'lon=$longitude',
      if (city != null) 'city=${Uri.encodeComponent(city)}',
    ];
    final path = params.isEmpty
        ? '/outfits/suggest'
        : '/outfits/suggest?${params.join('&')}';
    final res = await _api.get(path);
    if (res is! List) return [];
    return res
        .map((e) => Outfit.fromSuggestion(e as Map<String, dynamic>))
        .toList();
  }

  /// Öneri kartında beğendim (true) / beğenmedim (false) / geri al (null).
  Future<void> feedback(List<int> clothingIds, bool? liked) async {
    await _api.post('/outfits/feedback', body: {
      'clothing_ids': clothingIds,
      'liked': liked,
    });
  }

  /// Kaydetmeden önce seçilen parçaların uyum puanını hesaplar.
  Future<OutfitScore> evaluate(
    List<int> clothingIds, {
    int? occasionId,
  }) async {
    final res = await _api.post('/outfits/evaluate', body: {
      'clothing_ids': clothingIds,
      'occasion_id': ?occasionId,
    });
    return OutfitScore.fromJson(res as Map<String, dynamic>);
  }

  /// Boydan fotoğraftan ayrıştırılan, henüz kaydedilmemiş parçaların
  /// kombin olarak puanı (sunucuya hiçbir şey kaydedilmez).
  Future<OutfitScore> evaluateDraft(
    List<Map<String, dynamic>> parts, {
    int? occasionId,
  }) async {
    final res = await _api.post('/outfits/evaluate-draft', body: {
      'parts': parts,
      'occasion_id': ?occasionId,
    });
    return OutfitScore.fromJson(res as Map<String, dynamic>);
  }

  Future<Outfit> create(
    List<int> clothingIds, {
    List<int> occasionIds = const [],
    bool isFavorite = false,
    String? name,
    String? description,
    int? reservedEventId,
    bool fromPhoto = false,
    bool fromSuggestion = false,
  }) async {
    final res = await _api.post('/outfits/', body: {
      'clothing_ids': clothingIds,
      if (occasionIds.isNotEmpty) 'occasion_ids': occasionIds,
      'reserved_event_id': ?reservedEventId,
      'is_favorite': isFavorite,
      if (fromPhoto) 'from_photo': true,
      if (fromSuggestion) 'from_suggestion': true,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
    });
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  Future<Outfit> updateDetails(
    int id, {
    String? name,
    String? description,
  }) async {
    final res = await _api.patch('/outfits/$id', {
      'name': ?name,
      'description': ?description,
    });
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  /// Kombinin giyim geçmişi (tarih, puan, sıcaklık hissi, hava).
  Future<List<WearEntry>> getHistory(int id, {int limit = 50}) async {
    final res = await _api.get('/outfits/$id/history?limit=$limit');
    if (res is! List) return [];
    return res
        .map((e) => WearEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Outfit> setOccasions(int id, List<int> occasionIds) async {
    final res = await _api.patch(
      '/outfits/$id',
      {'occasion_ids': occasionIds},
    );
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  Future<Outfit> toggleFavorite(int id, bool isFavorite) async {
    final res = await _api.patch('/outfits/$id', {'is_favorite': isFavorite});
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  Future<void> delete(int id) async {
    await _api.delete('/outfits/$id');
  }

  /// Kombinin parçalar bir aradayken çekilmiş fotoğrafını yükler.
  Future<Outfit> uploadPhoto(int id, List<int> bytes, String filename) async {
    final res =
        await _api.uploadFile('/outfits/$id/photo', 'file', bytes, filename);
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  Future<Outfit> deletePhoto(int id) async {
    final res = await _api.delete('/outfits/$id/photo');
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  /// Kombini bir etkinlik için ayırır; eventId null ise ayırmayı kaldırır.
  Future<Outfit> setReservation(int id, int? eventId) async {
    final res = await _api.patch('/outfits/$id', {'reserved_event_id': eventId});
    return Outfit.fromJson(res as Map<String, dynamic>);
  }

  /// Kendi kurduğun kombin için "şu yerine bu" önerileri.
  Future<OutfitImprovement> improve(
    List<int> clothingIds, {
    int? occasionId,
    double? latitude,
    double? longitude,
    String? city,
  }) async {
    final res = await _api.post('/outfits/improve', body: {
      'clothing_ids': clothingIds,
      'occasion_id': ?occasionId,
      'lat': ?latitude,
      'lon': ?longitude,
      'city': ?city,
    });
    return OutfitImprovement.fromJson(res as Map<String, dynamic>);
  }

  /// Parçalar bir etkinlik için ayrılmış kombini kapsıyorsa çakışmayı döner.
  Future<ReservationConflict?> reservationCheck({
    List<int> clothingIds = const [],
    int? outfitId,
  }) async {
    final res = await _api.post('/outfits/reservation-check', body: {
      'clothing_ids': clothingIds,
      'outfit_id': ?outfitId,
    }) as Map<String, dynamic>;
    final event = ReservedEvent.maybe(res['event']);
    if (res['reserved'] != true || event == null) return null;
    return ReservationConflict(outfitId: res['outfit_id'] as int, event: event);
  }

  /// Mağazada dene: kaydedilmemiş parçanın dolapla kombinleri.
  Future<TryItemResult> tryItem({
    required String tempImage,
    required String category,
    String? mainCategory,
    int? occasionId,
    double? latitude,
    double? longitude,
    String? city,
  }) async {
    final res = await _api.post('/outfits/try-item', body: {
      'temp_image': tempImage,
      'category': category,
      'main_category': ?mainCategory,
      'occasion_id': ?occasionId,
      'lat': ?latitude,
      'lon': ?longitude,
      'city': ?city,
    });
    return TryItemResult.fromJson(res as Map<String, dynamic>);
  }
}
