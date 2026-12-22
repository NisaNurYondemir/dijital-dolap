import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/widgets/clothing_fields.dart';

/// Var olan bir kıyafetin bilgilerini düzenler (fotoğraf değişmez).
class EditClothingScreen extends StatefulWidget {
  const EditClothingScreen({super.key, required this.item});

  final ClothingItem item;

  @override
  State<EditClothingScreen> createState() => _EditClothingScreenState();
}

class _EditClothingScreenState extends State<EditClothingScreen> {
  late final TextEditingController _colorNameCtrl;
  late String _mainCategory;
  late String _category;
  late Set<String> _seasons; // boş = tüm mevsimler
  PickedColor? _pickedColor;
  String? _pattern;
  String? _patternScale;
  late bool _isDirty;
  late bool _needsIroning;
  late bool _rainSensitive;
  late bool _isIroned;

  bool _saving = false;
  bool _deleting = false;

  bool get _busy => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    _colorNameCtrl = TextEditingController(text: i.colorName ?? '');
    _category = i.category;
    _mainCategory = i.effectiveMainCategory;
    _seasons = parseSeasons(i.season);
    _pattern = i.pattern;
    _patternScale = i.patternScale;
    _isDirty = i.isDirty;
    _needsIroning = i.needsIroning;
    _rainSensitive = i.rainSensitive;
    _isIroned = i.isIroned;
  }

  @override
  void dispose() {
    _colorNameCtrl.dispose();
    super.dispose();
  }

  /// Haritada olmayan bir değer (ör. eski "unknown" kayıtlar) varsa
  /// dropdown çökmesin diye o değeri de listeye ekler.
  List<DropdownMenuItem<String>> _menuItems(
    Map<String, String> labels,
    String current,
    String currentLabel,
  ) {
    return [
      for (final e in labels.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
      if (!labels.containsKey(current))
        DropdownMenuItem(value: current, child: Text(currentLabel)),
    ];
  }

  /// Ana kategori değişince alt tür o kategorinin ilk alt türüne geçer
  /// (mevcut alt tür zaten o kategorideyse korunur).
  void _selectMain(String main) {
    final subtypes = subtypesOf(main);
    setState(() {
      _mainCategory = main;
      if (subtypes.isNotEmpty && !subtypes.contains(_category)) {
        _category = subtypes.first;
        _applyCategoryDefaults(_category);
      }
    });
  }

  /// Tür değişince otomatik değerler (sandalet yağmura dayanıksız, gömlek
  /// ütü ister, çizme kışlık). Yalnızca açılabilen bayraklar eklenir.
  void _applyCategoryDefaults(String category) {
    final f = categoryFlagDefaults(category);
    if (f.rainSensitive) _rainSensitive = true;
    if (f.needsIroning && !_needsIroning) {
      _needsIroning = true;
      _isIroned = true;
    }
    final season = categorySeasonDefault(category);
    if (season.isNotEmpty && _seasons.isEmpty) _seasons = season;
  }

  Future<void> _pickColor() async {
    final url = widget.item.imageUrlFor(ApiClient.baseUrl);
    if (url == null) return;
    final picked = await pickColorFromImage(context, NetworkImage(url));
    if (picked == null || !mounted) return;
    setState(() {
      _pickedColor = picked;
      if (picked.name != null) _colorNameCtrl.text = picked.name!;
    });
  }

  Future<void> _save() async {
    final provider = context.read<ClothingProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    setState(() => _saving = true);
    final name = _colorNameCtrl.text.trim();
    final patternChanged = _pattern != widget.item.pattern ||
        _patternScale != widget.item.patternScale;

    final categoryChanged = _category != widget.item.category ||
        _mainCategory != widget.item.effectiveMainCategory;

    final updated = await provider.updateItem(widget.item.id, {
      'category': _category,
      'main_category': _mainCategory,
      if (categoryChanged) 'category_source': 'manual',
      'season': joinSeasons(_seasons),
      'color_name': name.isEmpty ? null : name,
      if (_pickedColor != null) ...{
        'hue': _pickedColor!.hue,
        'saturation': _pickedColor!.saturation,
        'lightness': _pickedColor!.lightness,
      },
      'pattern': _pattern,
      'pattern_scale': _patternScale,
      if (patternChanged) 'pattern_source': 'manual',
      'is_dirty': _isDirty,
      'needs_ironing': _needsIroning,
      'rain_sensitive': _rainSensitive,
      'is_ironed': _needsIroning ? _isIroned : false,
    });

    if (!mounted) return;
    setState(() => _saving = false);

    if (updated != null) {
      navigator.pop(true);
      messenger.showSnackBar(const SnackBar(content: Text('Kıyafet güncellendi')));
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text(provider.error ?? 'Güncellenemedi')),
      );
    }
  }

  Future<void> _delete() async {
    final provider = context.read<ClothingProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kıyafet silinsin mi?'),
        content: const Text(
          'Bu kıyafetin yer aldığı kayıtlı kombinler de silinecek. '
          'Daha önce giydiysen giyim geçmişindeki kayıtların korunur. '
          'Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Sil',
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deleting = true);
    final ok = await provider.deleteItem(widget.item.id);
    if (!mounted) return;
    setState(() => _deleting = false);

    if (ok) {
      navigator.pop(true);
      messenger.showSnackBar(const SnackBar(content: Text('Kıyafet silindi')));
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text(provider.error ?? 'Silinemedi')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final url = item.imageUrlFor(ApiClient.baseUrl);
    final color = _pickedColor?.color ?? item.color;

    return Scaffold(
      appBar: AppBar(title: const Text('Kıyafeti düzenle')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            height: 220,
            decoration: BoxDecoration(
              color: context.colors.tile,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.colors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: url != null
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(Icons.broken_image_outlined,
                            size: 40, color: context.colors.onTile),
                      ),
                    ),
                  )
                : Center(
                    child: Icon(Icons.checkroom,
                        size: 48, color: context.colors.onTile),
                  ),
          ),
          const SizedBox(height: 24),
          DropdownButtonFormField<String>(
            style: Theme.of(context).textTheme.bodyLarge,
            key: ValueKey('main_$_mainCategory'),
            initialValue: _mainCategory,
            decoration: const InputDecoration(
              labelText: 'Ana kategori',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: _menuItems(
              {
                for (final e in kMainCategories.entries)
                  if (subtypesOf(e.key).isNotEmpty) e.key: e.value,
              },
              _mainCategory,
              mainCategoryLabel(_mainCategory),
            ),
            onChanged: _busy ? null : (v) => _selectMain(v ?? _mainCategory),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            style: Theme.of(context).textTheme.bodyLarge,
            key: ValueKey('cat_${_mainCategory}_$_category'),
            initialValue: _category,
            decoration: const InputDecoration(
              labelText: 'Tür',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.checkroom_outlined),
            ),
            items: _menuItems(
              {for (final s in subtypesOf(_mainCategory)) s: categoryLabel(s)},
              _category,
              categoryLabel(_category),
            ),
            onChanged: _busy
                ? null
                : (v) => setState(() {
                      _category = v ?? _category;
                      _applyCategoryDefaults(_category);
                    }),
          ),
          const SizedBox(height: 20),
          SeasonChips(
            selected: _seasons,
            enabled: !_busy,
            onChanged: (v) => setState(() => _seasons = v),
          ),
          const SizedBox(height: 20),
          ColorPickerRow(
            color: color,
            nameController: _colorNameCtrl,
            enabled: !_busy,
            onPick: url == null ? null : _pickColor,
          ),
          const SizedBox(height: 12),
          if (widget.item.palette.isNotEmpty) ...[
            Text('Renk paleti', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in widget.item.palette)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: context.colors.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: context.colors.line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: p.color,
                            shape: BoxShape.circle,
                            border: Border.all(color: context.colors.line),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text('${p.name ?? ''} %${p.percent}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
          ],
          DropdownButtonFormField<String>(
            style: Theme.of(context).textTheme.bodyLarge,
            key: ValueKey('pattern_$_pattern'),
            initialValue: _pattern,
            decoration: const InputDecoration(
              labelText: 'Desen',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.texture_outlined),
            ),
            items: [
              for (final e in kPatternLabels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: _busy ? null : (v) => setState(() => _pattern = v),
          ),
          if (const {'cizgili', 'ekose', 'puantiyeli'}.contains(_pattern)) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              style: Theme.of(context).textTheme.bodyLarge,
              key: ValueKey('scale_$_patternScale'),
              initialValue: _patternScale ?? 'bilinmiyor',
              decoration: const InputDecoration(
                labelText: 'Desen ölçeği',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.straighten),
              ),
              items: [
                for (final e in kPatternScaleLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged:
                  _busy ? null : (v) => setState(() => _patternScale = v),
            ),
          ],
          const SizedBox(height: 12),
          SwitchListTile(
            value: _isDirty,
            onChanged: _busy ? null : (v) => setState(() => _isDirty = v),
            title: const Text('Kirli'),
            secondary: const Icon(Icons.local_laundry_service_outlined),
          ),
          SwitchListTile(
            value: _needsIroning,
            onChanged: _busy ? null : (v) => setState(() => _needsIroning = v),
            title: const Text('Ütü gerekiyor'),
            secondary: const Icon(Icons.iron_outlined),
          ),
          if (_needsIroning)
            SwitchListTile(
              value: _isIroned,
              onChanged: _busy ? null : (v) => setState(() => _isIroned = v),
              title: const Text('Ütülendi'),
              secondary: const Icon(Icons.check_circle_outline),
            ),
          SwitchListTile(
            value: _rainSensitive,
            onChanged: _busy ? null : (v) => setState(() => _rainSensitive = v),
            title: const Text('Yağmura dayanıksız'),
            subtitle: const Text('Süet, keten gibi: yağmur ve karda önerilmez'),
            secondary: const Icon(Icons.umbrella_outlined),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.primary,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            icon: _saving
                ? SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: context.colors.slate),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(
              _saving ? 'Kaydediliyor...' : 'Kaydet',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            icon: const Icon(Icons.delete_outline),
            label: Text(_deleting ? 'Siliniyor...' : 'Kıyafeti sil'),
          ),
        ],
      ),
    );
  }
}