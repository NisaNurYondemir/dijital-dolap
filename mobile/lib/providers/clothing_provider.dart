import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/clothing_repository.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/analysis_result.dart';

class ClothingProvider extends ChangeNotifier {
  final _repo = ClothingRepository();

  List<ClothingItem> _items = [];
  bool _loading = false;
  String? _error;

  List<ClothingItem> get items => _items;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> loadAll() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _items = await _repo.getAll();
    } on ApiException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() => loadAll();

  /// Çıkışta çağrılır: önceki hesabın verisi bellekte kalmasın.
  void clear() {
    _items = [];
    _error = null;
    _loading = false;
    notifyListeners();
  }

  /// Yeni kıyafet ekle. Başarılıysa true döner.
  Future<bool> createItem(Map<String, dynamic> data) async {
    _error = null;
    notifyListeners();
    try {
      final created = await _repo.create(data);
      _items = [..._items, created];
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      notifyListeners();
      return false;
    }
  }

  /// Fotoğrafı kayıt açmadan analiz et. Başarısızsa null döner.
  Future<AnalysisResult?> analyzeImage(List<int> bytes, String filename) async {
    _error = null;
    notifyListeners();
    try {
      return await _repo.analyze(bytes, filename);
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      notifyListeners();
      return null;
    }
  }

  /// Analiz sonucunu (kullanıcının düzelttiği değerlerle) tek POST ile kaydet.
  Future<ClothingItem?> createFromAnalysis({
    required AnalysisResult analysis,
    required String category,
    String? mainCategory,
    required String season,
    String? colorName,
    String? pattern,
    String? patternScale,
    bool isDirty = false,
    bool needsIroning = false,
    bool rainSensitive = false,
    bool isIroned = false,
    // Damlalıkla seçilen renk (verilmezse analizdeki renk kullanılır)
    double? hue,
    double? saturation,
    double? lightness,
  }) async {
    _error = null;
    notifyListeners();
    try {
      final picked = hue != null && saturation != null && lightness != null;
      final effectivePattern = pattern ?? analysis.pattern;
      final effectiveScale = patternScale ?? analysis.patternScale;
      final manual = (pattern != null && pattern != analysis.pattern) ||
          (patternScale != null && patternScale != analysis.patternScale);
      // Kullanıcı CLIP önerisini değiştirmediyse kaynak 'clip', değiştirdiyse 'manual'.
      final clipChoice = category == analysis.category &&
          (mainCategory == null || mainCategory == analysis.mainCategory);
      double? confidence = clipChoice ? analysis.categoryConfidence : null;
      if (confidence == null) {
        for (final c in analysis.candidates) {
          if (c.category == category) confidence = c.probability;
        }
      }
      if (confidence != null && confidence > 1) confidence = confidence / 100;
      final item = await _repo.create({
        'category': category,
        'main_category': ?mainCategory,
        'category_source': clipChoice ? 'clip' : 'manual',
        'category_confidence': ?confidence,
        'season': season,
        'color_name': colorName,
        'hue': picked ? hue : analysis.hue,
        'saturation': picked ? saturation : analysis.saturation,
        'lightness': picked ? lightness : analysis.lightness,
        'palette': [
          for (final (i, p) in analysis.palette.indexed)
            if (i == 0 && picked)
              {
                // Seçilen renk baskın renk olur.
                'name': colorName,
                'hue': hue,
                'saturation': saturation,
                'lightness': lightness,
                'ratio': p.ratio,
              }
            else
              {
                'name': p.name,
                'hue': p.hue,
                'saturation': p.saturation,
                'lightness': p.lightness,
                'ratio': p.ratio,
              },
        ],
        'pattern': effectivePattern,
        'pattern_scale': effectiveScale,
        'pattern_source': manual ? 'manual' : analysis.patternSource,
        'pattern_confidence': analysis.patternConfidence,
        'is_dirty': isDirty,
        'needs_ironing': needsIroning,
        'rain_sensitive': rainSensitive,
        'is_ironed': isIroned,
        'temp_image': analysis.tempImage,
      });
      _items = [..._items, item];
      notifyListeners();
      return item;
    } on ApiException catch (e) {
      _error = e.statusCode == 410
          ? 'Fotoğrafın süresi doldu, lütfen tekrar seç.'
          : e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      notifyListeners();
      return null;
    }
  }

  /// Var olan kıyafetin bilgilerini güncelle (PATCH). Başarısızsa null döner.
  Future<ClothingItem?> updateItem(int id, Map<String, dynamic> data) async {
    _error = null;
    notifyListeners();
    try {
      final updated = await _repo.update(id, data);
      _items = [for (final i in _items) i.id == id ? updated : i];
      notifyListeners();
      return updated;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      notifyListeners();
      return null;
    }
  }

  /// Kıyafeti sil. Başarılıysa true döner.
  Future<bool> deleteItem(int id) async {
    _error = null;
    notifyListeners();
    try {
      await _repo.delete(id);
      _items = _items.where((i) => i.id != id).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _error = 'Bağlantı hatası: $e';
      notifyListeners();
      return false;
    }
  }
}