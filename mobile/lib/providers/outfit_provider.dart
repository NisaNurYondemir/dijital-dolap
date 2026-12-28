import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/outfit_score.dart';
import 'package:dijital_dolap/utils/error_text.dart';

class OutfitProvider extends ChangeNotifier {
  final _repo = OutfitRepository();

  List<Outfit> _outfits = [];
  List<Outfit> _suggestions = [];

  bool _outfitsLoading = false;
  bool _suggestionsLoading = false;

  String? _outfitsError;
  String? _suggestionsError;
  String? _mutationError;

  int _outfitsRequest = 0;
  int _suggestionsRequest = 0;

  List<Outfit> get outfits => _outfits;
  List<Outfit> get suggestions => _suggestions;

  /// Gösterilen öneri sayfasının başlangıcı ("Başka öneriler" için).
  int _suggestionsOffset = 0;
  int get suggestionsOffset => _suggestionsOffset;
  bool get outfitsLoading => _outfitsLoading;
  bool get suggestionsLoading => _suggestionsLoading;
  bool get loading => _outfitsLoading || _suggestionsLoading;
  String? get outfitsError => _outfitsError;
  String? get suggestionsError => _suggestionsError;

  /// Grup güncelleme gibi işlemlerin son hatası.
  String? get error => _mutationError;

  Future<void> loadAll() async {
    final request = ++_outfitsRequest;
    _outfitsLoading = true;
    _outfitsError = null;
    notifyListeners();
    try {
      final result = await _repo.getAll();
      if (request != _outfitsRequest) return;
      _outfits = result;
    } catch (e) {
      if (request != _outfitsRequest) return;
      _outfitsError = e.toString();
    } finally {
      if (request == _outfitsRequest) {
        _outfitsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadSuggestions({
    int? occasionId,
    double? latitude,
    double? longitude,
    String? city,
    int offset = 0,
    int day = 0, // 0 bugün, 1 yarın
  }) async {
    final request = ++_suggestionsRequest;
    _suggestionsLoading = true;
    _suggestionsError = null;
    notifyListeners();
    try {
      final result = await _repo.getSuggestions(
        occasionId: occasionId,
        latitude: latitude,
        longitude: longitude,
        city: city,
        offset: offset,
        day: day,
      );
      if (request != _suggestionsRequest) return;
      if (result.isEmpty && offset > 0) {
        // Yeni öneri kalmadı: baştan başla.
        _suggestionsOffset = 0;
        _suggestions = await _repo.getSuggestions(
          occasionId: occasionId,
          latitude: latitude,
          longitude: longitude,
          city: city,
          day: day,
        );
        if (request != _suggestionsRequest) return;
      } else {
        _suggestionsOffset = offset;
        _suggestions = result;
      }
    } catch (e) {
      if (request != _suggestionsRequest) return;
      _suggestionsError = e.toString();
    } finally {
      if (request == _suggestionsRequest) {
        _suggestionsLoading = false;
        notifyListeners();
      }
    }
  }

  final Map<String, Future<Outfit>> _savingOutfits = {};

  /// Aynı parçalar için devam eden kayıt varsa onu bekler (çift dokunma).
  /// [fromPhoto]: boydan fotoğraftan gelen kombinde kadraja girmeyen parça
  /// eksik olabilir; sunucu o kombini eksik diye reddetmez.
  Future<Outfit> saveOutfit(
    List<int> clothingIds, {
    List<int> occasionIds = const [],
    bool isFavorite = false,
    String? name,
    String? description,
    int? reservedEventId,
    bool fromPhoto = false,
    bool fromSuggestion = false,
  }) {
    final key = ([...clothingIds]..sort()).join(',');
    final running = _savingOutfits[key];
    if (running != null) return running;
    final future = _saveOutfit(
      clothingIds,
      occasionIds: occasionIds,
      isFavorite: isFavorite,
      name: name,
      description: description,
      reservedEventId: reservedEventId,
      fromPhoto: fromPhoto,
      fromSuggestion: fromSuggestion,
    ).whenComplete(() {
      // Blok gövde şart: `=> _savingOutfits.remove(key)` kaldırılan Future'ı
      // (yani bu future'ın kendisini) döndürür; whenComplete de onun
      // bitmesini bekleyince kayıt sonsuza kadar "yükleniyor" kalıyordu.
      _savingOutfits.remove(key);
    });
    _savingOutfits[key] = future;
    return future;
  }

  Future<Outfit> _saveOutfit(
    List<int> clothingIds, {
    List<int> occasionIds = const [],
    bool isFavorite = false,
    String? name,
    String? description,
    int? reservedEventId,
    bool fromPhoto = false,
    bool fromSuggestion = false,
  }) async {
    final outfit = await _repo.create(
      clothingIds,
      occasionIds: occasionIds,
      isFavorite: isFavorite,
      name: name,
      description: description,
      reservedEventId: reservedEventId,
      fromPhoto: fromPhoto,
      fromSuggestion: fromSuggestion,
    );
    // Sunucu aynı parçalardan oluşan kombini tekrar açmaz, mevcudu döner.
    _outfits.removeWhere((o) => o.id == outfit.id);
    _outfits.insert(0, outfit);
    notifyListeners();
    return outfit;
  }

  /// Kaydedilen öneriyi öneri listesinden hemen çıkarır (sayfa yenilenmeden).
  void dismissSuggestion(List<int> clothingIds) {
    final key = ([...clothingIds]..sort()).join(',');
    final before = _suggestions.length;
    _suggestions = [
      for (final s in _suggestions)
        if (([for (final c in s.clothes) c.id]..sort()).join(',') != key) s,
    ];
    if (_suggestions.length != before) notifyListeners();
  }

  /// Manuel kombin ekranında canlı uyum puanı için.
  Future<OutfitScore?> evaluate(
    List<int> clothingIds, {
    int? occasionId,
  }) async {
    try {
      final result = await _repo.evaluate(
        clothingIds,
        occasionId: occasionId,
      );
      _mutationError = null;
      return result;
    } catch (e) {
      _mutationError = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<bool> setOccasions(Outfit outfit, List<int> occasionIds) async {
    if (outfit.id == null) return false;
    try {
      final updated = await _repo.setOccasions(outfit.id!, occasionIds);
      final i = _outfits.indexWhere((o) => o.id == outfit.id);
      if (i != -1) {
        _outfits[i] = updated;
        notifyListeners();
      }
      _mutationError = null;
      return true;
    } catch (e) {
      _mutationError = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<Outfit> updateDetails(Outfit outfit, {String? name,
      String? description}) async {
    if (outfit.id == null) return outfit;
    try {
      final updated = await _repo.updateDetails(
        outfit.id!,
        name: name,
        description: description,
      );
      final i = _outfits.indexWhere((o) => o.id == outfit.id);
      if (i != -1) {
        _outfits[i] = updated;
        notifyListeners();
      }
      _mutationError = null;
      return updated;
    } catch (e) {
      _mutationError = e.toString();
      notifyListeners();
      return outfit;
    }
  }

  /// Kombin fotoğrafını yükler; [bytes] boşsa fotoğrafı kaldırır.
  /// Başarısızsa null döner, hata [error] içindedir.
  Future<Outfit?> setPhoto(Outfit outfit, List<int> bytes, String filename) async {
    if (outfit.id == null) return null;
    try {
      final updated = bytes.isEmpty
          ? await _repo.deletePhoto(outfit.id!)
          : await _repo.uploadPhoto(outfit.id!, bytes, filename);
      final i = _outfits.indexWhere((o) => o.id == outfit.id);
      if (i != -1) _outfits[i] = updated;
      _mutationError = null;
      notifyListeners();
      return updated;
    } catch (e) {
      _mutationError = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Kombini etkinlik için ayırır (eventId null: ayırmayı kaldırır).
  Future<Outfit?> setReservation(Outfit outfit, int? eventId) async {
    if (outfit.id == null) return null;
    try {
      final updated = await _repo.setReservation(outfit.id!, eventId);
      final i = _outfits.indexWhere((o) => o.id == outfit.id);
      if (i != -1) _outfits[i] = updated;
      _mutationError = null;
      notifyListeners();
      return updated;
    } catch (e) {
      _mutationError = friendlyError(e);
      notifyListeners();
      return null;
    }
  }

  /// Etkinlik için ayrılmış kombin (yoksa null).
  Outfit? reservedFor(int? eventId) {
    if (eventId == null) return null;
    for (final o in _outfits) {
      if (o.reservedEvent?.id == eventId) return o;
    }
    return null;
  }

  /// Kombini etkinliğe ayırır; henüz kaydedilmemiş öneriyi önce kaydeder.
  /// Etkinliğe daha önce ayrılmış başka kombin varsa onun yerine geçer.
  /// Başarısızsa null döner, hata [error] içindedir.
  Future<Outfit?> reserveForEvent(
    List<int> clothingIds, {
    int? outfitId,
    required int eventId,
    int? occasionId,
  }) async {
    if (_outfits.isEmpty) await loadAll();
    final previous = [
      for (final o in _outfits)
        if (o.reservedEvent?.id == eventId) o,
    ];
    Outfit? reserved;
    if (outfitId != null) {
      reserved = await setReservation(
        Outfit(id: outfitId, clothes: const []),
        eventId,
      );
    } else {
      try {
        reserved = await saveOutfit(
          clothingIds,
          occasionIds: [?occasionId],
          reservedEventId: eventId,
          fromSuggestion: true,
        );
      } catch (e) {
        _mutationError = friendlyError(e);
        notifyListeners();
        return null;
      }
      // Aynı parçalar başka etkinliğe ayrılmış bir kombinse sunucu onu
      // değiştirmeden döndürür; bu etkinliğe taşınır.
      if (reserved.reservedEvent?.id != eventId) {
        reserved = await setReservation(reserved, eventId);
      }
    }
    if (reserved == null) return null;
    for (final old in previous) {
      if (old.id != reserved.id) await setReservation(old, null);
    }
    return reserved;
  }

  Future<Outfit> toggleFavorite(Outfit outfit) async {
    if (outfit.id == null) return outfit;
    final updated = await _repo.toggleFavorite(outfit.id!, !outfit.isFavorite);
    final i = _outfits.indexWhere((o) => o.id == outfit.id);
    if (i != -1) {
      _outfits[i] = updated;
      notifyListeners();
    }
    return updated;
  }

  Future<void> deleteOutfit(int id) async {
    await _repo.delete(id);
    _outfits.removeWhere((o) => o.id == id);
    notifyListeners();
  }

  void clear() {
    // Devam eden isteklerin eski kullanıcı verisini geri yazmasını engelle.
    _outfitsRequest++;
    _suggestionsRequest++;
    _outfits = [];
    _suggestions = [];
    _outfitsLoading = false;
    _suggestionsLoading = false;
    _outfitsError = null;
    _suggestionsError = null;
    _mutationError = null;
    notifyListeners();
  }
}
