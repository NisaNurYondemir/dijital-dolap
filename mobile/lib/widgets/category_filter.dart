import 'package:flutter/material.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/theme/app_theme.dart';

/// İki seviyeli kategori seçimi (ana kategori -> alt tür).
///
/// Değer: [main] null = tümü; [sub] null = ana kategorinin tamamı.
class CategoryFilterValue {
  const CategoryFilterValue({this.main, this.sub});

  final String? main;
  final String? sub;

  /// Listede artık parçası kalmayan seçimi üst seviyeye indirir
  /// (düzenleme/silme sonrası boş kategoride takılı kalmamak için).
  CategoryFilterValue normalize(Iterable<String> categories) {
    final cats = categories.toSet();
    final m = main != null && cats.any((c) => mainOf(c) == main) ? main : null;
    final s = m != null && sub != null && cats.contains(sub) ? sub : null;
    return CategoryFilterValue(main: m, sub: s);
  }

  bool matches(String category) {
    if (sub != null) return category == sub;
    if (main != null) return mainOf(category) == main;
    return true;
  }
}

/// Ana kategori çipleri (Tümü, Üst giyim, Ayakkabı...) ve seçilen ana
/// kategorinin altındaki alt tür çipleri. Yalnızca dolapta bulunan
/// kategoriler ve yanlarında parça sayıları gösterilir; uzun yatay
/// kaydırma gerekmez.
class CategoryFilter extends StatelessWidget {
  const CategoryFilter({
    super.key,
    required this.categories,
    required this.value,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
  });

  /// Dolaptaki parçaların alt tür anahtarları (tekrarlı; sayım için).
  final List<String> categories;
  final CategoryFilterValue value;
  final ValueChanged<CategoryFilterValue> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final c in categories) {
      counts[c] = (counts[c] ?? 0) + 1;
    }
    final mainCounts = <String, int>{};
    for (final e in counts.entries) {
      final m = mainOf(e.key);
      mainCounts[m] = (mainCounts[m] ?? 0) + e.value;
    }
    final mains = kMainCategories.keys.where(mainCounts.containsKey).toList();
    final main = value.main;
    final subs = main == null
        ? const <String>[]
        : [
            ...subtypesOf(main).where(counts.containsKey),
            ...(counts.keys
                .where((c) => mainOf(c) == main && !kSubtypes.containsKey(c))
                .toList()
              ..sort()),
          ];

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Tümü'),
                selected: main == null,
                onSelected: (_) => onChanged(const CategoryFilterValue()),
              ),
              for (final m in mains)
                ChoiceChip(
                  label: Text(mainCategoryLabel(m)),
                  selected: main == m,
                  onSelected: (_) => onChanged(CategoryFilterValue(main: m)),
                ),
            ],
          ),
          if (subs.length > 1) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.line.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _sub('Tümü (${mainCounts[main]})', value.sub == null,
                      () => onChanged(CategoryFilterValue(main: main))),
                  for (final s in subs)
                    _sub('${categoryLabel(s)} (${counts[s]})', value.sub == s,
                        () => onChanged(CategoryFilterValue(main: main, sub: s))),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sub(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      visualDensity: VisualDensity.compact,
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
