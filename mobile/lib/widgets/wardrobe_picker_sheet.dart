import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/outfit_selection.dart';
import 'package:dijital_dolap/widgets/category_filter.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';

/// Dolaptan bir veya birkaç parça seçtirir (ör. giyilen kombine eklenen
/// atkı). [current] zaten kombinde olan parçalardır, listede gösterilmez;
/// ikinci pantolon ya da ayakkabı gibi onlarla çakışan parça eklenmez.
/// Vazgeçilirse null, seçilirse seçilen parçalar döner.
Future<List<ClothingItem>?> showWardrobePickerSheet(
  BuildContext context, {
  List<ClothingItem> current = const [],
  String title = 'Kombine parça ekle',
}) async {
  final clothing = context.read<ClothingProvider>();
  if (clothing.items.isEmpty) {
    await clothing.loadAll();
  }
  if (!context.mounted) return null;
  final currentIds = {for (final c in current) c.id};
  final items = clothing.items
      .where((c) => !c.isRemoved && !currentIds.contains(c.id))
      .toList();
  return showModalBottomSheet<List<ClothingItem>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => WardrobePicker(items: items, title: title, current: current),
  );
}

class WardrobePicker extends StatefulWidget {
  const WardrobePicker({
    super.key,
    required this.items,
    required this.title,
    this.current = const [],
  });

  final List<ClothingItem> items;
  final String title;

  /// Kombinde zaten bulunan parçalar.
  final List<ClothingItem> current;

  @override
  State<WardrobePicker> createState() => _WardrobePickerState();
}

class _WardrobePickerState extends State<WardrobePicker> {
  // Eklenen parça çoğunlukla aksesuar ya da dış giyim olur; yine de
  // filtre "Tümü" ile başlar, kullanıcı daraltır.
  CategoryFilterValue _filter = const CategoryFilterValue();
  final Set<int> _selected = {};

  /// Parçanın neden eklenemediği (bildirim çubuğu pencerenin altında kalır).
  String? _message;

  void _toggle(ClothingItem item) {
    if (_selected.contains(item.id)) {
      setState(() {
        _selected.remove(item.id);
        _message = null;
      });
      return;
    }
    final change = selectionChangeFor(item, [
      ...widget.current,
      for (final c in widget.items)
        if (_selected.contains(c.id)) c,
    ]);
    final clash = widget.current
        .where((c) => change.replaced.contains(c.id))
        .firstOrNull;
    setState(() {
      if (clash != null) {
        _message = 'Kombinde zaten ${categoryLabel(clash.category)} var. '
            'Değiştirmek için önce onu kombinden çıkar.';
      } else if (change.limitMessage != null) {
        _message = change.limitMessage;
      } else {
        _message = null;
        _selected
          ..removeAll(change.replaced)
          ..add(item.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        widget.items.where((c) => _filter.matches(c.category)).toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, scroll) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: context.colors.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: context.colors.ink,
                      )),
                ),
                FilledButton(
                  key: const Key('wardrobe-picker-done'),
                  onPressed: _selected.isEmpty
                      ? null
                      : () => Navigator.pop(context, [
                            for (final c in widget.items)
                              if (_selected.contains(c.id)) c,
                          ]),
                  style: FilledButton.styleFrom(
                    backgroundColor: context.colors.primary,
                  ),
                  child: Text(_selected.isEmpty
                      ? 'Ekle'
                      : 'Ekle (${_selected.length})'),
                ),
              ],
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                _message!,
                style: TextStyle(fontSize: 12.5, color: context.colors.warning),
              ),
            ),
          CategoryFilter(
            categories: [for (final c in widget.items) c.category],
            value: _filter,
            onChanged: (v) => setState(() => _filter = v),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Eklenebilecek parça yok.',
                        style: TextStyle(color: context.colors.slate),
                      ),
                    ),
                  )
                : GridView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final item = visible[i];
                      final on = _selected.contains(item.id);
                      return GestureDetector(
                        key: Key('pick-${item.id}'),
                        onTap: () => _toggle(item),
                        child: Column(
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  LayoutBuilder(
                                    builder: (_, box) => ClothingThumb(
                                      item: item,
                                      width: box.maxWidth,
                                      height: box.maxHeight,
                                    ),
                                  ),
                                  if (on)
                                    Container(
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        border: Border.all(
                                          color: context.colors.accent,
                                          width: 3,
                                        ),
                                      ),
                                      alignment: Alignment.topRight,
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(Icons.check_circle,
                                          color: context.colors.accent),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              categoryLabel(item.category),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.ink,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
