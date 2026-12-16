import 'package:flutter/material.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';

/// Tüm kıyafet türlerinden (ana kategoriye göre gruplu, aranabilir) seçim.
///
/// Görüntü modeli doğru türü aday olarak sunmasa bile (ör. gömleği
/// trençkot sanması) kullanıcı buradan istediği türü seçebilir.
Future<String?> showCategoryPickerSheet(
  BuildContext context, {
  String? selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CategoryPickerSheet(selected: selected),
  );
}

class _CategoryPickerSheet extends StatefulWidget {
  const _CategoryPickerSheet({this.selected});

  final String? selected;

  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
  String _query = '';

  static String _fold(String s) => s
      .toLowerCase()
      .replaceAll('ı', 'i')
      .replaceAll('İ', 'i')
      .replaceAll('ş', 's')
      .replaceAll('ğ', 'g')
      .replaceAll('ü', 'u')
      .replaceAll('ö', 'o')
      .replaceAll('ç', 'c');

  @override
  Widget build(BuildContext context) {
    final q = _fold(_query.trim());
    final textTheme = Theme.of(context).textTheme;
    final sections = <Widget>[];
    for (final main in kMainCategories.entries) {
      final subtypes = subtypesOf(main.key)
          .where((s) =>
              q.isEmpty ||
              _fold(categoryLabel(s)).contains(q) ||
              _fold(main.value).contains(q))
          .toList();
      if (subtypes.isEmpty) continue;
      sections.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(main.value, style: textTheme.titleSmall),
      ));
      sections.add(Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in subtypes)
            ChoiceChip(
              label: Text(categoryLabel(s)),
              selected: widget.selected == s,
              onSelected: (_) => Navigator.of(context).pop(s),
            ),
        ],
      ));
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, controller) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Tür seç', style: textTheme.titleLarge),
            const SizedBox(height: 10),
            TextField(
              autofocus: false,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Ara: gömlek, bot, atkı...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            Expanded(
              child: sections.isEmpty
                  ? const Center(child: Text('Eşleşen tür yok'))
                  : ListView(controller: controller, children: sections),
            ),
          ],
        ),
      ),
    );
  }
}
