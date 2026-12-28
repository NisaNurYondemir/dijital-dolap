import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/outfit.dart';

/// Kombinin ayrıldığı ileri tarihli etkinlik.
class ReservedEvent {
  final int id;
  final String title;
  final DateTime eventDate;
  final String message; // "Düğün (20 Ocak) için ayrıldı"

  const ReservedEvent({
    required this.id,
    required this.title,
    required this.eventDate,
    required this.message,
  });

  static ReservedEvent? maybe(dynamic json) {
    if (json is! Map) return null;
    return ReservedEvent(
      id: json['id'] as int,
      title: json['title'] as String? ?? '',
      eventDate: DateTime.parse(json['event_date'] as String).toLocal(),
      message: json['message'] as String? ?? '',
    );
  }
}

/// "Şu yerine bu" ya da "şunu ekle" önerisi.
class OutfitAlternative {
  final ClothingItem item;
  final int? replacesId; // ekleme önerisinde null
  final double score;
  final double gain;
  final String reason;
  final List<int> clothingIds;

  const OutfitAlternative({
    required this.item,
    required this.replacesId,
    required this.score,
    required this.gain,
    required this.reason,
    required this.clothingIds,
  });

  factory OutfitAlternative.fromJson(Map<String, dynamic> json) {
    return OutfitAlternative(
      item: ClothingItem.fromJson(json['item'] as Map<String, dynamic>),
      replacesId: json['replaces_id'] as int?,
      score: (json['score'] as num).toDouble(),
      gain: (json['gain'] as num).toDouble(),
      reason: json['reason'] as String? ?? '',
      clothingIds: [
        for (final id in json['clothing_ids'] as List<dynamic>) id as int,
      ],
    );
  }

  int get percent => (score * 100).round();
}

/// POST /outfits/improve yanıtı.
class OutfitImprovement {
  final double score;
  final String? weather;
  final List<String> weakPairs;
  final List<OutfitAlternative> swaps;
  final List<OutfitAlternative> additions;
  final List<String> tips;

  const OutfitImprovement({
    required this.score,
    this.weather,
    this.weakPairs = const [],
    this.swaps = const [],
    this.additions = const [],
    this.tips = const [],
  });

  factory OutfitImprovement.fromJson(Map<String, dynamic> json) {
    List<OutfitAlternative> alts(String key) => [
          for (final e in json[key] as List<dynamic>? ?? const [])
            OutfitAlternative.fromJson(e as Map<String, dynamic>),
        ];
    return OutfitImprovement(
      score: (json['score'] as num?)?.toDouble() ?? 0,
      weather: json['weather'] as String?,
      weakPairs: [
        for (final e in json['weak_pairs'] as List<dynamic>? ?? const [])
          (e as Map<String, dynamic>)['reason'] as String,
      ],
      swaps: alts('swaps'),
      additions: alts('additions'),
      tips: [
        for (final e in json['tips'] as List<dynamic>? ?? const []) '$e',
      ],
    );
  }

  bool get isEmpty =>
      weakPairs.isEmpty && swaps.isEmpty && additions.isEmpty && tips.isEmpty;
}

/// POST /outfits/try-item yanıtı (mağazada dene).
class TryItemResult {
  final double compatibility;
  final String verdict;
  final int matchingCount;
  final List<Outfit> outfits;
  final List<String> tips;

  const TryItemResult({
    required this.compatibility,
    required this.verdict,
    required this.matchingCount,
    required this.outfits,
    required this.tips,
  });

  factory TryItemResult.fromJson(Map<String, dynamic> json) {
    return TryItemResult(
      compatibility: (json['compatibility'] as num?)?.toDouble() ?? 0,
      verdict: json['verdict'] as String? ?? '',
      matchingCount: json['matching_count'] as int? ?? 0,
      outfits: [
        for (final e in json['outfits'] as List<dynamic>? ?? const [])
          Outfit.fromSuggestion(e as Map<String, dynamic>),
      ],
      tips: [for (final e in json['tips'] as List<dynamic>? ?? const []) '$e'],
    );
  }

  int get percent => (compatibility * 100).round();
}

/// Giyilmek istenen parçaların ayrılmış bir kombinle çakışması.
class ReservationConflict {
  final int outfitId;
  final ReservedEvent event;

  const ReservationConflict({required this.outfitId, required this.event});
}
