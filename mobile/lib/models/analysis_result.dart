import 'package:flutter/material.dart';

import 'palette_color.dart';

/// CLIP'in önerdiği tek bir kategori adayı.
class CategoryCandidate {
  final String category;
  final double probability; // backend 0-1 ya da 0-100 gönderebilir

  const CategoryCandidate({required this.category, required this.probability});

  factory CategoryCandidate.fromJson(dynamic json) {
    if (json is Map) {
      final cat = json['category'] ?? json['label'] ?? json['name'] ?? '';
      final prob = json['probability'] ?? json['prob'] ?? json['score'] ?? 0;
      return CategoryCandidate(
        category: cat.toString(),
        probability: (prob as num).toDouble(),
      );
    }
    if (json is List && json.length >= 2) {
      return CategoryCandidate(
        category: json[0].toString(),
        probability: (json[1] as num).toDouble(),
      );
    }
    return const CategoryCandidate(category: '', probability: 0);
  }

  /// "%91,8" gibi gösterim için yüzde değeri
  double get percent => probability <= 1 ? probability * 100 : probability;
}

/// CLIP'in önerdiği bir ana kategori adayı (alt tür olasılıklarının toplamı).
class MainCandidate {
  final String mainCategory;
  final double probability;

  const MainCandidate({required this.mainCategory, required this.probability});

  factory MainCandidate.fromJson(dynamic json) {
    if (json is Map) {
      final main = json['main_category'] ?? json['category'] ?? '';
      final prob = json['probability'] ?? 0;
      return MainCandidate(
        mainCategory: main.toString(),
        probability: (prob as num).toDouble(),
      );
    }
    if (json is List && json.length >= 2) {
      return MainCandidate(
        mainCategory: json[0].toString(),
        probability: (json[1] as num).toDouble(),
      );
    }
    return const MainCandidate(mainCategory: '', probability: 0);
  }

  double get percent => probability <= 1 ? probability * 100 : probability;
}

/// POST /clothes/analyze yanıtı (kayıt açmadan yapılan analiz).
class AnalysisResult {
  final String tempImage;
  final String previewPath;
  final String category;
  /// Seçilen ana kategorinin içinden CLIP'in en olası alt türleri.
  final List<CategoryCandidate> candidates;
  /// Ana kategori (eski backend göndermezse null).
  final String? mainCategory;
  final List<MainCandidate> mainCandidates;
  /// Seçilen alt türün olasılığı (0-1).
  final double? categoryConfidence;
  final String season;
  final double? hue;
  final double? saturation;
  final double? lightness;
  final String? colorName;
  final List<PaletteEntry> palette;
  final String? pattern;
  final String? patternScale;
  final double? patternConfidence;
  final String? patternSource;

  const AnalysisResult({
    required this.tempImage,
    required this.previewPath,
    required this.category,
    required this.candidates,
    this.mainCategory,
    this.mainCandidates = const [],
    this.categoryConfidence,
    required this.season,
    this.hue,
    this.saturation,
    this.lightness,
    this.colorName,
    this.palette = const [],
    this.pattern,
    this.patternScale,
    this.patternConfidence,
    this.patternSource,
  });

  factory AnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['category_candidates'];
    final rawMains = json['main_candidates'];
    return AnalysisResult(
      tempImage: json['temp_image'] as String,
      previewPath: json['preview_path'] as String,
      category: json['category'] as String,
      candidates: rawCandidates is List
          ? rawCandidates.map(CategoryCandidate.fromJson).toList()
          : const [],
      mainCategory: json['main_category'] as String?,
      mainCandidates: rawMains is List
          ? rawMains.map(MainCandidate.fromJson).toList()
          : const [],
      categoryConfidence: (json['category_confidence'] as num?)?.toDouble(),
      season: json['season'] as String,
      hue: (json['hue'] as num?)?.toDouble(),
      saturation: (json['saturation'] as num?)?.toDouble(),
      lightness: (json['lightness'] as num?)?.toDouble(),
      colorName: json['color_name'] as String?,
      palette: parsePalette(json['palette']),
      pattern: json['pattern'] as String?,
      patternScale: json['pattern_scale'] as String?,
      patternConfidence: (json['pattern_confidence'] as num?)?.toDouble(),
      patternSource: json['pattern_source'] as String?,
    );
  }

  /// Önizleme görselinin tam adresi
  String previewUrlFor(String baseUrl) {
    final p = previewPath.startsWith('/') ? previewPath.substring(1) : previewPath;
    return '$baseUrl/$p';
  }

  Color? get color {
    if (hue == null || saturation == null || lightness == null) return null;
    return HSLColor.fromAHSL(
      1.0,
      hue!.clamp(0, 360).toDouble(),
      (saturation! / 100).clamp(0, 1).toDouble(),
      (lightness! / 100).clamp(0, 1).toDouble(),
    ).toColor();
  }
}