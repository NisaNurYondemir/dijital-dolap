import 'package:dijital_dolap/models/clothing_item.dart';

class PackingDay {
  final DateTime date;
  final String? weather;
  final List<String> events;
  final List<int> itemIds;
  final String? note;

  const PackingDay({
    required this.date,
    this.weather,
    this.events = const [],
    this.itemIds = const [],
    this.note,
  });

  factory PackingDay.fromJson(Map<String, dynamic> json) {
    return PackingDay(
      date: DateTime.parse(json['date'] as String),
      weather: json['weather'] as String?,
      events: (json['events'] as List? ?? const []).map((e) => '$e').toList(),
      itemIds: (json['item_ids'] as List? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      note: json['note'] as String?,
    );
  }
}

class PackingGroup {
  final String key;
  final String label;
  final int count;
  const PackingGroup(this.key, this.label, this.count);
}

/// POST /packing/plan yanıtı: gün gün kombin + valiz listesi.
class PackingPlan {
  final String? city;
  final int days;
  final DateTime startDate;
  final DateTime endDate;
  final bool hasForecast;
  final String summary;
  final List<PackingGroup> groups;
  final List<ClothingItem> items;
  final List<PackingDay> dayPlans;
  final List<String> extras;
  final List<String> warnings;

  const PackingPlan({
    this.city,
    required this.days,
    required this.startDate,
    required this.endDate,
    required this.hasForecast,
    required this.summary,
    required this.groups,
    required this.items,
    required this.dayPlans,
    required this.extras,
    required this.warnings,
  });

  ClothingItem? itemById(int id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  factory PackingPlan.fromJson(Map<String, dynamic> json) {
    List<String> strings(dynamic v) =>
        (v as List? ?? const []).map((e) => '$e').toList();
    return PackingPlan(
      city: json['city'] as String?,
      days: json['days'] as int? ?? 0,
      startDate: DateTime.parse(json['start_date'] as String),
      endDate: DateTime.parse(json['end_date'] as String),
      hasForecast: json['has_forecast'] == true,
      summary: json['summary']?.toString() ?? '',
      groups: (json['groups'] as List? ?? const [])
          .map((e) => e as Map<String, dynamic>)
          .map((e) => PackingGroup(
                e['key']?.toString() ?? '',
                e['label']?.toString() ?? '',
                (e['count'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
      items: (json['items'] as List? ?? const [])
          .map((e) => ClothingItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      dayPlans: (json['day_plans'] as List? ?? const [])
          .map((e) => PackingDay.fromJson(e as Map<String, dynamic>))
          .toList(),
      extras: strings(json['extras']),
      warnings: strings(json['warnings']),
    );
  }
}
