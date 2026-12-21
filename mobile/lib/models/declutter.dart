class DeclutterCandidate {
  final int id;
  final String category;
  final String? colorName;
  final String? imagePath;
  final int days;
  final int wearCount;
  final List<String> reasons;

  const DeclutterCandidate({
    required this.id,
    required this.category,
    this.colorName,
    this.imagePath,
    required this.days,
    required this.wearCount,
    required this.reasons,
  });

  factory DeclutterCandidate.fromJson(Map<String, dynamic> json) {
    return DeclutterCandidate(
      id: json['id'] as int? ?? 0,
      category: json['category']?.toString() ?? '',
      colorName: json['color_name']?.toString(),
      imagePath: json['image_path']?.toString(),
      days: json['days'] as int? ?? 0,
      wearCount: json['wear_count'] as int? ?? 0,
      reasons: (json['reasons'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }
}

/// Şimdiye kadar bağışlanan / satılan / geri dönüştürülen parçalar.
class RemovalSummary {
  final Map<String, int> counts;
  final int total;
  final String message;

  const RemovalSummary({
    required this.counts,
    required this.total,
    required this.message,
  });

  factory RemovalSummary.fromJson(Map<String, dynamic> json) {
    final raw = json['counts'] as Map<String, dynamic>? ?? const {};
    return RemovalSummary(
      counts: {for (final e in raw.entries) e.key: (e.value as num).toInt()},
      total: json['total'] as int? ?? 0,
      message: json['message']?.toString() ?? '',
    );
  }
}

class DeclutterData {
  final List<DeclutterCandidate> candidates;
  final RemovalSummary removed;
  final int snoozeDays;

  const DeclutterData({
    required this.candidates,
    required this.removed,
    required this.snoozeDays,
  });

  factory DeclutterData.fromJson(Map<String, dynamic> json) {
    return DeclutterData(
      candidates: (json['candidates'] as List? ?? const [])
          .map((e) => DeclutterCandidate.fromJson(e as Map<String, dynamic>))
          .toList(),
      removed: RemovalSummary.fromJson(
          json['removed'] as Map<String, dynamic>? ?? const {}),
      snoozeDays: json['snooze_days'] as int? ?? 90,
    );
  }
}
