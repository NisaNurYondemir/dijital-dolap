import 'package:flutter/material.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/preferences.dart';
import 'package:dijital_dolap/theme/app_theme.dart';

/// Kombin tercihlerinin bölümleri. Kayıt sonrası tanıtım akışı her bölümü
/// ayrı bir adımda, Ayarlar > Kombin tercihleri hepsini tek listede
/// gösterir. Bölümler taslağı ([UserPreferences]) doğrudan değiştirir ve
/// [onChanged] ile ekranı yeniler. Yeni soru eklemek için buraya bir
/// bölüm ekleyip iki ekrandaki listeye koymak yeterli.

/// İstenmeyen parça seçiminde sunulan alt türler (en sık tartışılanlar).
const List<String> kExcludableSubtypes = [
  'tayt', 'esofman', 'esofmanust', 'sort', 'atlet', 'hoodie', 'sweatshirt',
  'jean', 'etek', 'elbise', 'sneaker', 'topuklu', 'sandalet', 'terlik',
];

const List<String> kWeekdayNames = [
  'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar',
];

class PrefSectionHeader extends StatelessWidget {
  const PrefSectionHeader(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: const TextStyle(fontSize: 13, color: AppColors.slate),
            ),
          ],
        ],
      ),
    );
  }
}

/// Çoklu seçim çipleri.
class _MultiChips extends StatelessWidget {
  const _MultiChips({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<PrefOption> options;
  final Set<String> selected;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final o in options)
          FilterChip(
            label: Text(o.label),
            selected: selected.contains(o.key),
            onSelected: (v) {
              v ? selected.add(o.key) : selected.remove(o.key);
              onChanged();
            },
          ),
      ],
    );
  }
}

/// Tek seçim çipleri; seçili olana tekrar dokununca seçim kalkar.
class _SingleChips extends StatelessWidget {
  const _SingleChips({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<PrefOption> options;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o.label),
            selected: value == o.key,
            onSelected: (v) => onChanged(v ? o.key : null),
          ),
      ],
    );
  }
}

class StyleSection extends StatelessWidget {
  const StyleSection({super.key, required this.prefs, required this.onChanged});

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Tarzın',
          subtitle: 'Birden fazla seçebilirsin. Kombin kaydettikçe öneriler '
              'senin giydiklerinden de öğrenir; bu seçim ilk fikir olur.',
        ),
        _MultiChips(
          options: prefs.options.styles,
          selected: prefs.styles,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class ColorsSection extends StatelessWidget {
  const ColorsSection({super.key, required this.prefs, required this.onChanged});

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Renk paletin',
          subtitle: 'Hangi tonlar sana daha çok yakışıyor?',
        ),
        _MultiChips(
          options: prefs.options.palette,
          selected: prefs.palette,
          onChanged: onChanged,
        ),
        const SizedBox(height: 18),
        const PrefSectionHeader(
          'Sevmediğin renkler',
          subtitle: 'Bu tonlardaki parçalar sana hiç önerilmez.',
        ),
        _MultiChips(
          options: prefs.options.avoidColors,
          selected: prefs.avoidColors,
          onChanged: onChanged,
        ),
        const SizedBox(height: 18),
        const PrefSectionHeader(
          'Sevmediğin desenler',
          subtitle: 'Bu desenlerdeki parçalar sana hiç önerilmez.',
        ),
        _MultiChips(
          options: prefs.options.avoidPatterns,
          selected: prefs.avoidPatterns,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class HijabSection extends StatelessWidget {
  const HijabSection({super.key, required this.prefs, required this.onChanged});

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Tesettür',
          subtitle: 'Açıksa her kombin önerisine dolabındaki şallarından '
              'renge en uygun olanı eklenir.',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: prefs.hijab,
          title: const Text('Tesettürlü giyiniyorum',
              style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text(
            'Şallarını "Şal", kışlık atkılarını "Atkı" türüyle ekle.',
            style: TextStyle(fontSize: 12),
          ),
          onChanged: (v) {
            prefs.hijab = v;
            if (v) prefs.applyHijabSuggestions();
            onChanged();
          },
        ),
        if (prefs.hijab && prefs.options.hijabSuggestedExclusions.isNotEmpty)
          Text(
            '${prefs.options.hijabSuggestedExclusions.map(categoryLabel).join(' ve ')} '
            '"Hiçbir kombinde" listesine eklendi; istersen bir sonraki '
            'bölümden kaldırabilirsin.',
            style: const TextStyle(fontSize: 12, color: AppColors.slate),
          ),
      ],
    );
  }
}

class ExclusionsSection extends StatelessWidget {
  const ExclusionsSection({
    super.key,
    required this.prefs,
    required this.onChanged,
  });

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final subtypes = [
      for (final s in kExcludableSubtypes)
        if (kSubtypes.containsKey(s)) PrefOption(s, categoryLabel(s)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Giymek istemediğin parçalar',
          subtitle: 'Örneğin okulda tayt, eşofman ya da şort giymek '
              'istemiyorsan seç. Bu parçalar o kombinlerde önerilmez.',
        ),
        for (final occ in prefs.options.exclusionOccasions)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            initiallyExpanded: occ.key == 'school',
            title: Text(occ.label,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(
              _summary(prefs.exclusions[occ.key]),
              style: const TextStyle(fontSize: 12),
            ),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedAlignment: Alignment.centerLeft,
            children: [
              _MultiChips(
                options: subtypes,
                selected: prefs.exclusions.putIfAbsent(occ.key, () => <String>{}),
                onChanged: onChanged,
              ),
            ],
          ),
      ],
    );
  }

  static String _summary(Set<String>? keys) {
    if (keys == null || keys.isEmpty) return 'Hepsi olur';
    return keys.map(categoryLabel).join(', ');
  }
}

class ComfortSection extends StatelessWidget {
  const ComfortSection({super.key, required this.prefs, required this.onChanged});

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final o = prefs.options;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader('Ayakkabı tercihin'),
        _SingleChips(
          options: o.shoes,
          value: prefs.shoes,
          onChanged: (v) {
            prefs.shoes = v;
            onChanged();
          },
        ),
        const SizedBox(height: 18),
        const PrefSectionHeader(
          'Üşüme / sıcaklama',
          subtitle: 'Mont ve kalın parça önerilerini ayarlar. Giydiklerine '
              'verdiğin "üşüdüm / sıcakladım" geri bildirimleri zamanla '
              'bunu düzeltir.',
        ),
        _SingleChips(
          options: o.thermal,
          value: prefs.thermal,
          onChanged: (v) {
            prefs.thermal = v;
            onChanged();
          },
        ),
        const SizedBox(height: 18),
        const PrefSectionHeader(
          'Aynı parçayı ne sıklıkla giyersin?',
          subtitle: 'Bu süreden önce aynı parça daha az önerilir.',
        ),
        _SingleChips(
          options: [
            for (final d in o.repeatDays)
              PrefOption('$d', d == 7 ? 'Haftada bir' : '$d günde bir'),
          ],
          value: prefs.repeatDays?.toString(),
          onChanged: (v) {
            prefs.repeatDays = v == null ? null : int.parse(v);
            onChanged();
          },
        ),
      ],
    );
  }
}

class ScheduleSection extends StatelessWidget {
  const ScheduleSection({super.key, required this.prefs, required this.onChanged});

  final UserPreferences prefs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Haftalık programın',
          subtitle: 'Hangi günler okula, işe ya da spora gidiyorsun? '
              'Haftalık planlayıcı boş günleri buna göre doldurur. '
              'Boş bırakılan günler günlük sayılır.',
        ),
        for (var d = 0; d < 7; d++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 84,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(kWeekdayNames[d],
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                Expanded(
                  child: _MultiChips(
                    options: prefs.options.scheduleTypes,
                    selected: prefs.schedule.putIfAbsent('$d', () => <String>{}),
                    onChanged: onChanged,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
