import 'package:flutter/foundation.dart';
import 'package:dijital_dolap/data/wear_repository.dart';
import 'package:dijital_dolap/models/wear_entry.dart';

class WearProvider extends ChangeNotifier {
  final _repo = WearRepository();

  List<WearEntry> _entries = [];
  bool _loading = false;
  String? _error;

  List<WearEntry> get entries => _entries;
  bool get loading => _loading;
  String? get error => _error;

  double? get averageRating {
    final rated = _entries.where((e) => e.hasRating).toList();
    if (rated.isEmpty) return null;
    final total = rated.fold<int>(0, (sum, e) => sum + e.rating!);
    return total / rated.length;
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _entries = await _repo.getAll();
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Devam eden aynı istekler: çift dokunuşta ikinci kayıt gönderilmez.
  final Map<String, Future<WearEntry?>> _inflight = {};

  Future<WearEntry?> log({
    int? outfitId,
    List<int>? clothingIds,
    int? rating,
    String? occasion,
    int? occasionGroupId,
    String? note,
  }) {
    final key = 'o$outfitId|${([...?clothingIds]..sort()).join(',')}';
    final running = _inflight[key];
    if (running != null) return running;
    final future = _log(
      outfitId: outfitId,
      clothingIds: clothingIds,
      rating: rating,
      occasion: occasion,
      occasionGroupId: occasionGroupId,
      note: note,
    ).whenComplete(() {
      // Blok gövde şart: `=> _inflight.remove(key)` kaldırılan Future'ı
      // (yani bu future'ın kendisini) döndürür; whenComplete de onun
      // bitmesini bekleyince kayıt sonsuza kadar "yükleniyor" kalıyordu.
      _inflight.remove(key);
    });
    _inflight[key] = future;
    return future;
  }

  Future<WearEntry?> _log({
    int? outfitId,
    List<int>? clothingIds,
    int? rating,
    String? occasion,
    int? occasionGroupId,
    String? note,
  }) async {
    try {
      final entry = await _repo.log(
        outfitId: outfitId,
        clothingIds: clothingIds,
        rating: rating,
        occasion: occasion,
        occasionGroupId: occasionGroupId,
        note: note,
      );
      // Sunucu aynı gün aynı parçaları tekrar kaydetmez, mevcut kaydı döner.
      _entries.removeWhere((e) => e.id == entry.id);
      _entries.insert(0, entry);
      _error = null;
      notifyListeners();
      return entry;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<bool> updateEntry(
    WearEntry entry, {
    int? rating,
    int? comfort,
    String? occasion,
    int? occasionGroupId,
    String? note,
  }) async {
    try {
      final updated = await _repo.update(
        entry.id,
        rating: rating,
        comfort: comfort,
        occasion: occasion,
        occasionGroupId: occasionGroupId,
        note: note,
      );
      final i = _entries.indexWhere((e) => e.id == entry.id);
      if (i != -1) {
        _entries[i] = updated;
        notifyListeners();
      }
      _error = null;
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Sunucudan dönen güncel kaydı listeye işler.
  void _replace(WearEntry updated) {
    final i = _entries.indexWhere((e) => e.id == updated.id);
    if (i != -1) _entries[i] = updated;
    _error = null;
    notifyListeners();
  }

  Future<WearEntry?> _change(Future<WearEntry> Function() call) async {
    try {
      final updated = await call();
      _replace(updated);
      return updated;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Giyilmiş kombine dolaptan parça ekler (ör. öneriye eklenen atkı).
  Future<WearEntry?> addItems(int id, List<int> clothingIds) =>
      _change(() => _repo.addItems(id, clothingIds));

  Future<WearEntry?> removeItem(int id, int clothingId) =>
      _change(() => _repo.removeItem(id, clothingId));

  /// Kombinin parçalar bir aradayken çekilmiş fotoğrafını yükler.
  Future<WearEntry?> uploadPhoto(int id, List<int> bytes, String filename) =>
      _change(() => _repo.uploadPhoto(id, bytes, filename));

  Future<WearEntry?> deletePhoto(int id) =>
      _change(() => _repo.deletePhoto(id));

  Future<bool> delete(int id) async {
    try {
      await _repo.delete(id);
      _entries.removeWhere((e) => e.id == id);
      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  void clear() {
    _entries = [];
    _error = null;
    notifyListeners();
  }
}
