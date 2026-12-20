import 'package:dijital_dolap/models/clothing_item.dart';

/// Bir giyim kaydı: kombin veya tek tek parçalar + puan/amaç/not.
class WearEntry {
  final int id;
  final int? outfitId;
  final DateTime? wornAt;
  final int? rating;
  /// Sıcaklık hissi: -2 çok üşüdüm ... 0 tam ayarında ... +2 çok sıcakladım.
  final int? comfort;
  final String? occasion;
  final int? occasionGroupId;
  final String? note;
  final double? weatherTemp;
  final String? weatherCondition;
  final List<ClothingItem> clothes;
  /// Kombinin giyilmiş, parçalar bir aradayken çekilmiş fotoğrafı.
  final String? photoPath;
  /// Kullanıcının giyerken kombine kendi eklediği parçalar (ör. atkı).
  final Set<int> extraIds;

  const WearEntry({
    required this.id,
    this.outfitId,
    this.wornAt,
    this.rating,
    this.comfort,
    this.occasion,
    this.occasionGroupId,
    this.note,
    this.weatherTemp,
    this.weatherCondition,
    required this.clothes,
    this.photoPath,
    this.extraIds = const {},
  });

  factory WearEntry.fromJson(Map<String, dynamic> json) {
    return WearEntry(
      id: json['id'] as int,
      outfitId: json['outfit_id'] as int?,
      wornAt: json['worn_at'] != null
          ? DateTime.parse(json['worn_at'] as String)
          : null,
      rating: json['rating'] as int?,
      comfort: json['comfort'] as int?,
      occasion: json['occasion'] as String?,
      occasionGroupId: json['occasion_group_id'] as int?,
      note: json['note'] as String?,
      weatherTemp: (json['weather_temp'] as num?)?.toDouble(),
      weatherCondition: json['weather_condition'] as String?,
      clothes: (json['clothes'] as List<dynamic>? ?? [])
          .map((e) => ClothingItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      photoPath: json['photo_path'] as String?,
      extraIds: {
        for (final e in (json['extra_ids'] as List<dynamic>? ?? const []))
          e as int,
      },
    );
  }

  bool get hasPhoto => photoPath != null && photoPath!.isNotEmpty;

  /// Fotoğrafın tam adresi (yoksa null).
  String? photoUrlFor(String baseUrl) {
    if (!hasPhoto) return null;
    final p = photoPath!.replaceAll('\\', '/');
    return '$baseUrl/${p.startsWith('/') ? p.substring(1) : p}';
  }

  bool isExtra(int clothingId) => extraIds.contains(clothingId);

  bool get hasRating => rating != null && rating! > 0;

  String get comfortLabel {
    switch (comfort) {
      case -2:
        return 'Çok üşüdüm';
      case -1:
        return 'Biraz üşüdüm';
      case 0:
        return 'Tam ayarında';
      case 1:
        return 'Biraz sıcakladım';
      case 2:
        return 'Çok sıcakladım';
      default:
        return '';
    }
  }

  /// Comfort ikonu için emoji: soğuk soldan, sıcak sağdan.
  String get comfortEmoji {
    switch (comfort) {
      case -2:
        return '🥶';
      case -1:
        return '❄️';
      case 0:
        return '👌';
      case 1:
        return '☀️';
      case 2:
        return '🥵';
      default:
        return '';
    }
  }
}


/// Geçmişteki bir kombinin ayrıntısı: parçalar (silinenler işaretli),
/// uyum puanları ve modelin yorumları (GET /wear/{id}/detail).
class WearDetail {
  final WearEntry entry;
  final String? outfitName;
  final double? score;
  final double? colorScore;
  final double? patternScore;
  final double? occasionScore;
  final List<String> reasons;
  final Set<int> removedIds;

  const WearDetail({
    required this.entry,
    this.outfitName,
    this.score,
    this.colorScore,
    this.patternScore,
    this.occasionScore,
    this.reasons = const [],
    this.removedIds = const {},
  });

  factory WearDetail.fromJson(Map<String, dynamic> json) {
    double? d(String k) => (json[k] as num?)?.toDouble();
    return WearDetail(
      entry: WearEntry.fromJson(json['entry'] as Map<String, dynamic>),
      outfitName: json['outfit_name'] as String?,
      score: d('score'),
      colorScore: d('color_score'),
      patternScore: d('pattern_score'),
      occasionScore: d('occasion_score'),
      reasons: (json['reasons'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      removedIds: {
        for (final e in (json['removed_ids'] as List<dynamic>? ?? const []))
          e as int,
      },
    );
  }
}
