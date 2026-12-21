/// Kombin tercihleri (kayıt sonrası tanıtım akışı ve Ayarlar > Kombin
/// tercihleri). Sunucu: GET/PUT /settings/preferences.
///
/// Kesin kurallar (tesettür, istenmeyen parça/renk/desen) kaydedildiği an
/// uygulanır; yumuşak tercihler (tarz, palet, ayakkabı, üşüme, tekrar
/// aralığı) öğrenilen tarzla harmanlanır. Giyim geçmişi silinmez.
library;

class PrefOption {
  final String key;
  final String label;
  const PrefOption(this.key, this.label);

  static List<PrefOption> listFrom(dynamic raw) => [
        for (final o in (raw as List? ?? const []))
          PrefOption(
            (o as Map)['key'].toString(),
            o['label'].toString(),
          ),
      ];
}

/// Sunucunun sunduğu seçenekler (etiketler tek kaynaktan gelir).
class PreferenceOptions {
  final List<PrefOption> styles;
  final List<PrefOption> palette;
  final List<PrefOption> avoidColors;
  final List<PrefOption> avoidPatterns;
  final List<PrefOption> shoes;
  final List<PrefOption> thermal;
  final List<int> repeatDays;
  final List<PrefOption> scheduleTypes;
  final List<PrefOption> exclusionOccasions;
  final List<String> hijabSuggestedExclusions;

  const PreferenceOptions({
    this.styles = const [],
    this.palette = const [],
    this.avoidColors = const [],
    this.avoidPatterns = const [],
    this.shoes = const [],
    this.thermal = const [],
    this.repeatDays = const [],
    this.scheduleTypes = const [],
    this.exclusionOccasions = const [],
    this.hijabSuggestedExclusions = const [],
  });

  factory PreferenceOptions.fromJson(Map<String, dynamic> j) =>
      PreferenceOptions(
        styles: PrefOption.listFrom(j['styles']),
        palette: PrefOption.listFrom(j['palette']),
        avoidColors: PrefOption.listFrom(j['avoid_colors']),
        avoidPatterns: PrefOption.listFrom(j['avoid_patterns']),
        shoes: PrefOption.listFrom(j['shoes']),
        thermal: PrefOption.listFrom(j['thermal']),
        repeatDays: [
          for (final d in (j['repeat_days'] as List? ?? const [])) d as int,
        ],
        scheduleTypes: PrefOption.listFrom(j['schedule_types']),
        exclusionOccasions: PrefOption.listFrom(j['exclusion_occasions']),
        hijabSuggestedExclusions: [
          for (final s in (j['hijab_suggested_exclusions'] as List? ?? const []))
            s.toString(),
        ],
      );
}

/// Düzenlenebilir tercih taslağı. Ekranlar alanları doğrudan değiştirir,
/// kaydederken [toJson] gönderilir.
class UserPreferences {
  bool hijab;
  Set<String> styles;
  Set<String> palette;
  Set<String> avoidColors;
  Set<String> avoidPatterns;
  String? shoes;
  String? thermal;
  int? repeatDays;

  /// "0" (Pazartesi) .. "6" (Pazar) -> etkinlik tipleri.
  Map<String, Set<String>> schedule;

  /// "all" ve etkinlik tipleri -> istenmeyen alt türler.
  Map<String, Set<String>> exclusions;
  bool onboarded;
  PreferenceOptions options;

  UserPreferences({
    this.hijab = false,
    Set<String>? styles,
    Set<String>? palette,
    Set<String>? avoidColors,
    Set<String>? avoidPatterns,
    this.shoes,
    this.thermal,
    this.repeatDays,
    Map<String, Set<String>>? schedule,
    Map<String, Set<String>>? exclusions,
    this.onboarded = false,
    this.options = const PreferenceOptions(),
  })  : styles = styles ?? {},
        palette = palette ?? {},
        avoidColors = avoidColors ?? {},
        avoidPatterns = avoidPatterns ?? {},
        schedule = schedule ?? {},
        exclusions = exclusions ?? {};

  static Set<String> _set(dynamic raw) =>
      {for (final v in (raw as List? ?? const [])) v.toString()};

  static Map<String, Set<String>> _map(dynamic raw) => {
        for (final e in ((raw as Map?) ?? const {}).entries)
          e.key.toString(): _set(e.value),
      };

  factory UserPreferences.fromJson(Map<String, dynamic> j) => UserPreferences(
        hijab: j['hijab'] == true,
        styles: _set(j['styles']),
        palette: _set(j['palette']),
        avoidColors: _set(j['avoid_colors']),
        avoidPatterns: _set(j['avoid_patterns']),
        shoes: j['shoes'] as String?,
        thermal: j['thermal'] as String?,
        repeatDays: j['repeat_days'] as int?,
        schedule: _map(j['schedule']),
        exclusions: _map(j['exclusions']),
        onboarded: j['onboarded'] == true,
        options: PreferenceOptions.fromJson(
          (j['options'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
      );

  Map<String, dynamic> toJson() => {
        'hijab': hijab,
        'styles': styles.toList(),
        'palette': palette.toList(),
        'avoid_colors': avoidColors.toList(),
        'avoid_patterns': avoidPatterns.toList(),
        'shoes': shoes,
        'thermal': thermal,
        'repeat_days': repeatDays,
        'schedule': {
          for (final e in schedule.entries)
            if (e.value.isNotEmpty) e.key: e.value.toList(),
        },
        'exclusions': {
          for (final e in exclusions.entries) e.key: e.value.toList(),
        },
      };

  /// Tesettür açılınca "Hiçbir kombinde" listesine önerilen parçaları ekler
  /// (kullanıcı kaldırabilir).
  void applyHijabSuggestions() {
    final all = exclusions.putIfAbsent('all', () => <String>{});
    all.addAll(options.hijabSuggestedExclusions);
  }
}
