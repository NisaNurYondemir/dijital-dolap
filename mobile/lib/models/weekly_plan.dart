import 'package:dijital_dolap/models/clothing_item.dart';

/// "Bu hafta ne giysem" planlayıcısının modelleri.

class PlanEventInput {
  final String title;
  final int? occasionGroupId;
  final String? occasionType;
  final int? eventId; // takvimde zaten olan olay

  const PlanEventInput({
    required this.title,
    this.occasionGroupId,
    this.occasionType,
    this.eventId,
  });

  factory PlanEventInput.fromJson(Map<String, dynamic> json) => PlanEventInput(
    title: json['title']?.toString() ?? '',
    occasionGroupId: json['occasion_group_id'] as int?,
    occasionType: json['occasion_type']?.toString(),
    eventId: json['event_id'] as int?,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    if (occasionGroupId != null) 'occasion_group_id': occasionGroupId,
    if (occasionType != null) 'occasion_type': occasionType,
    if (eventId != null) 'event_id': eventId,
  };
}

/// Kullanıcının bir gün için girdiği etkinlikler.
class PlanDayInput {
  final DateTime date;
  final String weekday;
  final List<PlanEventInput> events;
  bool singleOutfit;

  PlanDayInput({
    required this.date,
    required this.weekday,
    List<PlanEventInput>? events,
    this.singleOutfit = true,
  }) : events = events ?? [];

  Map<String, dynamic> toJson() => {
    'date': isoDate(date),
    'single_outfit': singleOutfit,
    'events': events.map((e) => e.toJson()).toList(),
  };
}

class PlanOption {
  final List<int> itemIds;
  final double score;
  final List<String> reasons;

  const PlanOption({
    required this.itemIds,
    required this.score,
    required this.reasons,
  });

  factory PlanOption.fromJson(Map<String, dynamic> json) => PlanOption(
    itemIds: (json['item_ids'] as List? ?? []).map((e) => e as int).toList(),
    score: (json['score'] as num?)?.toDouble() ?? 0,
    reasons: (json['reasons'] as List? ?? []).map((e) => '$e').toList(),
  );
}

class PlanSlot {
  final String key;
  final String title;
  final bool combined;
  final List<PlanEventInput> events;
  final String? note;
  PlanOption? chosen;
  final List<PlanOption> alternatives;

  /// Takvimde bu etkinliğe kendi ayırdığın kombin: planlayıcı dokunmaz.
  final bool fixed;
  final int? reservedOutfitId;

  /// Başka günde yaptığın değişiklik yüzünden (parça kirli kalacağı için)
  /// bu yuvanın kombini yeniden seçildi.
  final bool updated;

  /// Temiz kıyafet yetmedi: kombin ancak önce çamaşır yıkanırsa giyilir.
  final bool laundryShort;

  PlanSlot({
    required this.key,
    required this.title,
    required this.combined,
    required this.events,
    this.note,
    this.chosen,
    required this.alternatives,
    this.fixed = false,
    this.reservedOutfitId,
    this.updated = false,
    this.laundryShort = false,
  });

  factory PlanSlot.fromJson(Map<String, dynamic> json) => PlanSlot(
    key: json['key']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    combined: json['combined'] as bool? ?? false,
    events: (json['events'] as List? ?? [])
        .map((e) => PlanEventInput.fromJson(e as Map<String, dynamic>))
        .toList(),
    note: json['note']?.toString(),
    chosen: json['chosen'] == null
        ? null
        : PlanOption.fromJson(json['chosen'] as Map<String, dynamic>),
    alternatives: (json['alternatives'] as List? ?? [])
        .map((e) => PlanOption.fromJson(e as Map<String, dynamic>))
        .toList(),
    fixed: json['fixed'] as bool? ?? false,
    reservedOutfitId: json['reserved_outfit_id'] as int?,
    updated: json['updated'] as bool? ?? false,
    laundryShort: json['laundry_short'] as bool? ?? false,
  );

  /// Bir alternatifi seçer; önceki seçim alternatiflere geri döner.
  void choose(PlanOption option) {
    final previous = chosen;
    alternatives.remove(option);
    if (previous != null) alternatives.insert(0, previous);
    chosen = option;
  }
}

class PlanDay {
  final DateTime date;
  final String weekday;
  final String? weatherHeadline;
  final List<PlanSlot> slots;

  const PlanDay({
    required this.date,
    required this.weekday,
    this.weatherHeadline,
    required this.slots,
  });

  factory PlanDay.fromJson(Map<String, dynamic> json) => PlanDay(
    date: DateTime.parse(json['date'] as String),
    weekday: json['weekday']?.toString() ?? '',
    weatherHeadline: json['weather_headline']?.toString(),
    slots: (json['slots'] as List? ?? [])
        .map((e) => PlanSlot.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class PlanBonus {
  final int itemId;
  final bool neverWorn;
  final int? daysSince;
  final String slotKey;
  final String slotTitle;
  final String message;
  final PlanOption option;

  const PlanBonus({
    required this.itemId,
    required this.neverWorn,
    this.daysSince,
    required this.slotKey,
    required this.slotTitle,
    required this.message,
    required this.option,
  });

  factory PlanBonus.fromJson(Map<String, dynamic> json) => PlanBonus(
    itemId: json['item_id'] as int? ?? 0,
    neverWorn: json['never_worn'] as bool? ?? false,
    daysSince: json['days_since'] as int?,
    slotKey: json['slot_key']?.toString() ?? '',
    slotTitle: json['slot_title']?.toString() ?? '',
    message: json['message']?.toString() ?? '',
    option: PlanOption.fromJson(json['option'] as Map<String, dynamic>),
  );
}

class WeeklyPlan {
  final DateTime start;
  final String label;
  final bool hasForecast;
  final List<PlanDay> days;
  final PlanBonus? bonus;
  final Map<int, ClothingItem> items;

  const WeeklyPlan({
    required this.start,
    required this.label,
    required this.hasForecast,
    required this.days,
    this.bonus,
    required this.items,
  });

  /// Yeniden planlanan hafta; +1 öneri ve parça bilgileri öncekinden korunur
  /// (öneri kartı seçim yaptıkça değişmesin).
  WeeklyPlan replannedWith(WeeklyPlan fresh) => WeeklyPlan(
    start: fresh.start,
    label: fresh.label,
    hasForecast: fresh.hasForecast,
    days: fresh.days,
    bonus: bonus,
    items: {...items, ...fresh.items},
  );

  /// Mevcut seçimler: yeniden planlarken korunur.
  List<Map<String, dynamic>> lockedJson() => [
    for (final d in days)
      for (final s in d.slots)
        if (!s.fixed && s.chosen != null && s.chosen!.itemIds.isNotEmpty)
          {'key': s.key, 'item_ids': s.chosen!.itemIds},
  ];

  /// Dolabın haftaya yetmediği günler (gün adları, tarih sırasıyla).
  ///
  /// missing: hiç kombin çıkmadı; laundry: önce çamaşır gerekiyor;
  /// repeated: aynı üst ve alt (ya da elbise) haftada daha önce giyiliyor.
  ({List<String> missing, List<String> laundry, List<String> repeated})
  shortages() {
    final missing = <String>[];
    final laundry = <String>[];
    final repeated = <String>[];
    final worn = <String>{};
    void add(List<String> list, PlanDay d) {
      if (!list.contains(d.weekday)) list.add(d.weekday);
    }

    for (final d in days) {
      final today = <String>{};
      for (final s in d.slots) {
        final chosen = s.chosen;
        if (chosen == null) {
          add(missing, d);
          continue;
        }
        final body = _bodyKey(chosen.itemIds);
        if (s.laundryShort) {
          add(laundry, d);
        } else if (worn.contains(body)) {
          add(repeated, d);
        }
        if (body.isNotEmpty) today.add(body);
      }
      worn.addAll(today);
    }
    return (missing: missing, laundry: laundry, repeated: repeated);
  }

  String _bodyKey(List<int> ids) {
    const body = {'ust', 'alt', 'tek'};
    final out = [
      for (final id in ids)
        if (body.contains(items[id]?.effectiveMainCategory)) id,
    ]..sort();
    return out.join(',');
  }

  /// Son yeniden planlamada değişen yuvalar ("Per · Okul").
  List<String> updatedLabels() => [
    for (final d in days)
      for (final s in d.slots)
        if (s.updated) '${d.weekday} · ${s.title}',
  ];

  factory WeeklyPlan.fromJson(Map<String, dynamic> json) => WeeklyPlan(
    start: DateTime.parse(json['start'] as String),
    label: json['label']?.toString() ?? '',
    hasForecast: json['has_forecast'] as bool? ?? false,
    days: (json['days'] as List? ?? [])
        .map((e) => PlanDay.fromJson(e as Map<String, dynamic>))
        .toList(),
    bonus: json['bonus'] == null
        ? null
        : PlanBonus.fromJson(json['bonus'] as Map<String, dynamic>),
    items: itemsById(json['items']),
  );

  PlanSlot? slot(String key) {
    for (final d in days) {
      for (final s in d.slots) {
        if (s.key == key) return s;
      }
    }
    return null;
  }

  /// Ayırma isteği gövdesi: her yuvanın seçili kombini.
  Map<String, dynamic> reserveJson() => {
    'start': isoDate(start),
    'slots': [
      for (final d in days)
        for (final s in d.slots)
          if (!s.fixed && s.chosen != null && s.chosen!.itemIds.isNotEmpty)
            {
              'date': isoDate(d.date),
              'item_ids': s.chosen!.itemIds,
              'events': s.events.map((e) => e.toJson()).toList(),
              'single_outfit': s.combined || s.events.length < 2,
            },
    ],
  };
}

/// Haftanın kayıtlı durumu: takvim olayları (ön doldurma) + ayrılmış plan.
class WeekState {
  final DateTime start;
  final String label;
  final bool reserved;
  final List<WeekStateDay> days;
  final Map<int, ClothingItem> items;

  const WeekState({
    required this.start,
    required this.label,
    required this.reserved,
    required this.days,
    required this.items,
  });

  factory WeekState.fromJson(Map<String, dynamic> json) => WeekState(
    start: DateTime.parse(json['start'] as String),
    label: json['label']?.toString() ?? '',
    reserved: json['reserved'] as bool? ?? false,
    days: (json['days'] as List? ?? [])
        .map((e) => WeekStateDay.fromJson(e as Map<String, dynamic>))
        .toList(),
    items: itemsById(json['items']),
  );
}

class ReservedSlot {
  final int outfitId;
  final String title;
  final List<int> itemIds;

  const ReservedSlot({
    required this.outfitId,
    required this.title,
    required this.itemIds,
  });

  factory ReservedSlot.fromJson(Map<String, dynamic> json) => ReservedSlot(
    outfitId: json['outfit_id'] as int? ?? 0,
    title: json['title']?.toString() ?? '',
    itemIds: (json['item_ids'] as List? ?? []).map((e) => e as int).toList(),
  );
}

class WeekStateDay {
  final DateTime date;
  final String weekday;
  final bool singleOutfit;
  final List<PlanEventInput> events;
  final List<ReservedSlot> reserved;

  const WeekStateDay({
    required this.date,
    required this.weekday,
    required this.singleOutfit,
    required this.events,
    required this.reserved,
  });

  factory WeekStateDay.fromJson(Map<String, dynamic> json) => WeekStateDay(
    date: DateTime.parse(json['date'] as String),
    weekday: json['weekday']?.toString() ?? '',
    singleOutfit: json['single_outfit'] as bool? ?? true,
    events: (json['events'] as List? ?? [])
        .map((e) => PlanEventInput.fromJson(e as Map<String, dynamic>))
        .toList(),
    reserved: (json['reserved'] as List? ?? [])
        .map((e) => ReservedSlot.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

/// Takvimde parıldayacak planlı günler.
class PlannedDays {
  final Set<DateTime> days;
  final List<(DateTime, DateTime)> weeks;

  const PlannedDays({this.days = const {}, this.weeks = const []});

  factory PlannedDays.fromJson(Map<String, dynamic> json) => PlannedDays(
    days: (json['days'] as List? ?? [])
        .map((e) => DateTime.parse(e as String))
        .toSet(),
    weeks: (json['weeks'] as List? ?? []).map((e) {
      final m = e as Map<String, dynamic>;
      return (
        DateTime.parse(m['start'] as String),
        DateTime.parse(m['end'] as String),
      );
    }).toList(),
  );

  /// Bugünü veya ileriyi kapsayan ilk planlı hafta.
  (DateTime, DateTime)? get upcoming {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final w in weeks) {
      if (!w.$2.isBefore(today)) return w;
    }
    return null;
  }
}

Map<int, ClothingItem> itemsById(dynamic list) {
  final out = <int, ClothingItem>{};
  for (final e in (list as List? ?? [])) {
    final item = ClothingItem.fromJson(e as Map<String, dynamic>);
    out[item.id] = item;
  }
  return out;
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
