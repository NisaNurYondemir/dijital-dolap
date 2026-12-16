import 'package:flutter/material.dart';

import 'clothing_categories.dart';
import 'palette_color.dart';

class ClothingItem {
  final int id;                    // backend int
  final int userId;
  final String category;           // alt tür anahtarı (ör. "tshirt", "pantolon")
  final String? mainCategory;      // ana kategori (ör. "ust", "alt"); eski kayıtta null olabilir
  final String? categorySource;    // clip | manual
  final String season;             // "yaz", "kis", "ilkbahar", "sonbahar", "tum"
  final double? hue;               // 0-360
  final double? saturation;        // 0-100
  final double? lightness;         // 0-100
  final String? colorName;
  final List<PaletteEntry> palette;
  final String? pattern; // duz/cizgili/ekose/...
  final String? patternScale; // ince/orta/iri/bilinmiyor
  final double? patternConfidence;
  final String? patternSource; // zero_shot/probe/manual
  final bool isDirty;
  final bool needsIroning;

  /// Kullanıcı işareti: süet, keten vb. yağmur/karda önerilmez.
  final bool rainSensitive;
  final bool isIroned;
  final int wearCountSinceWash; // son yıkamadan beri giyilme sayısı
  final String? imagePath;         // "uploads/xxx.png"
  final DateTime createdAt;

  /// Dolaptan silindiyse (geçmişte görünmeye devam eder) silinme zamanı.
  final DateTime? deletedAt;

  const ClothingItem({
    required this.id,
    required this.userId,
    required this.category,
    this.mainCategory,
    this.categorySource,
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
    required this.isDirty,
    required this.needsIroning,
    required this.isIroned,
    this.rainSensitive = false,
    this.wearCountSinceWash = 0,
    this.imagePath,
    required this.createdAt,
    this.deletedAt,
  });

  /// Backend'den gelen JSON'u modele çevir
  factory ClothingItem.fromJson(Map<String, dynamic> json) {
    return ClothingItem(
      id: json['id'] as int,
      userId: json['user_id'] as int,
      category: json['category'] as String,
      mainCategory: json['main_category'] as String?,
      categorySource: json['category_source'] as String?,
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
      isDirty: json['is_dirty'] as bool,
      needsIroning: json['needs_ironing'] as bool,
      isIroned: json['is_ironed'] as bool,
      rainSensitive: json['rain_sensitive'] as bool? ?? false,
      wearCountSinceWash: json['wear_count_since_wash'] as int? ?? 0,
      imagePath: json['image_path'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      deletedAt: json['deleted_at'] != null
          ? DateTime.tryParse(json['deleted_at'] as String)
          : null,
    );
  }

  /// Görsel URL'i (backend /uploads altında servis ediyor)
  String? imageUrlFor(String baseUrl) {
    if (imagePath == null) return null;
    final p = imagePath!.replaceAll('\\', '/');
    return '$baseUrl/${p.startsWith('/') ? p.substring(1) : p}';
  }

  /// HSL'den Flutter Color'a çevir (hue 0-360, s 0-100, l 0-100)
  Color? get color {
    if (hue == null || saturation == null || lightness == null) return null;
    return HSLColor.fromAHSL(
      1.0,
      hue!.clamp(0, 360),
      (saturation! / 100).clamp(0, 1),
      (lightness! / 100).clamp(0, 1),
    ).toColor();
  }

  /// Kayıtlı ana kategori yoksa alt türden hesaplanır.
  String get effectiveMainCategory {
    final stored = mainCategory;
    if (stored != null && stored.isNotEmpty && stored != 'diger') return stored;
    return mainOf(category);
  }

  /// Parça dolaptan kaldırılmış mı (yalnızca geçmiş kayıtlarında görünür).
  bool get isRemoved => deletedAt != null;

  bool get isWearable => !isDirty && (!needsIroning || isIroned);
}