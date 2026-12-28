import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/analysis_result.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/palette_color.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/screens/outfit_photo_screen.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/widgets/category_picker_sheet.dart';
import 'package:dijital_dolap/widgets/clothing_fields.dart';
import 'package:dijital_dolap/widgets/data_sharing.dart';
import 'package:dijital_dolap/widgets/thinking_bear.dart';

/// CLIP alt tür olasılığı bunun altındaysa kullanıcıdan kontrol istenir.
const double kLowCategoryConfidence = 0.30;

class AddClothingScreen extends StatefulWidget {
  const AddClothingScreen({super.key});

  @override
  State<AddClothingScreen> createState() => _AddClothingScreenState();
}

class _AddClothingScreenState extends State<AddClothingScreen> {
  final _colorNameCtrl = TextEditingController();
  final _picker = ImagePicker();

  XFile? _picked; // seçilen orijinal fotoğraf
  Uint8List? _previewBytes; // seçim anında okunan baytlar (web uyumlu)
  AnalysisResult? _analysis; // analiz sonucu
  bool _analyzing = false;
  bool _saving = false;

  String _mainCategory = 'ust';
  String _category = 'tshirt';
  Set<String> _seasons = {}; // boş = tüm mevsimler
  bool _seasonsTouched = false;
  bool _flagsTouched = false;
  PickedColor? _pickedColor; // damlalıkla seçilen renk
  String? _pattern;
  String? _patternScale;
  bool _isDirty = false;
  bool _needsIroning = false;
  bool _rainSensitive = false;
  bool _isIroned = false;

  @override
  void dispose() {
    _colorNameCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      // Telefon fotoğrafları 12-50 MP olabiliyor; tam boyutta göndermek
      // yüklemeyi ve analizi yavaşlatıyor, 10 MB sınırına da takılabiliyor.
      // Kategori/renk tahmini için 1600 piksel fazlasıyla yeterli.
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _picked = picked;
        _previewBytes = bytes;
        _analysis = null;
      });
      await _analyze();
    } catch (e) {
      if (mounted) _snack('Fotoğraf seçilemedi: $e');
    }
  }

  Future<void> _analyze() async {
    final picked = _picked;
    final bytes = _previewBytes;
    if (picked == null || bytes == null) return;

    setState(() => _analyzing = true);
    final provider = context.read<ClothingProvider>();
    final filename = picked.name;

    final result = await provider.analyzeImage(bytes, filename);
    if (!mounted) return;

    setState(() {
      _analyzing = false;
      if (result != null) {
        _analysis = result;
        // Tanınmayan bir tür gelirse sessizce "Tişört" seçilmez; tür boş
        // kalır ve kullanıcı seçene kadar kaydet butonu kapalı olur.
        final known = kCategoryLabels.containsKey(result.category);
        _category = known ? result.category : '';
        final main = result.mainCategory;
        _mainCategory = main != null &&
                kMainCategories.containsKey(main) &&
                subtypesOf(main).isNotEmpty &&
                (!known || subtypesOf(main).contains(_category))
            ? main
            : (known ? mainOf(_category) : 'ust');
        _seasonsTouched = false;
        _flagsTouched = false;
        _pickedColor = null;
        _seasons = parseSeasons(result.season);
        if (_category.isNotEmpty) _applyCategoryDefaults(_category);
        _colorNameCtrl.text = result.colorName ?? '';
        _pattern = result.pattern;
        _patternScale = result.patternScale;
      }
    });

    if (result == null) {
      _snack(provider.error ?? 'Fotoğraf analiz edilemedi');
    } else {
      // Gönüllü veri paylaşımı: daha önce sorulmadıysa bir kez sorulur.
      await askDataSharingOnce(context);
    }
  }

  Future<void> _openOutfitPhoto() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const OutfitPhotoScreen()),
    );
    if (saved == true && mounted) Navigator.of(context).pop(true);
  }

  void _reset() {
    setState(() {
      _picked = null;
      _previewBytes = null;
      _analysis = null;
      _colorNameCtrl.clear();
      _pattern = null;
      _patternScale = null;
      _isDirty = false;
      _needsIroning = false;
      _rainSensitive = false;
      _isIroned = false;
      _pickedColor = null;
      _seasonsTouched = false;
      _flagsTouched = false;
    });
  }

  /// Kategoriye göre otomatik değerler: kullanıcı elle değiştirmediyse
  /// mevsim ve bayraklar (yağmur, ütü) kategoriye göre ayarlanır.
  void _applyCategoryDefaults(String category) {
    if (!_seasonsTouched) _seasons = categorySeasonDefault(category);
    if (!_flagsTouched) {
      final f = categoryFlagDefaults(category);
      _rainSensitive = f.rainSensitive;
      _needsIroning = f.needsIroning;
      _isIroned = f.isIroned;
    }
  }

  void _setCategory(String category) {
    setState(() {
      _category = category;
      _applyCategoryDefaults(category);
    });
  }

  Future<void> _pickColor() async {
    final analysis = _analysis;
    final ImageProvider? image = analysis != null
        ? NetworkImage(analysis.previewUrlFor(ApiClient.baseUrl))
        : (_previewBytes != null ? MemoryImage(_previewBytes!) : null);
    if (image == null) return;
    final picked = await pickColorFromImage(context, image);
    if (picked == null || !mounted) return;
    setState(() {
      _pickedColor = picked;
      if (picked.name != null) _colorNameCtrl.text = picked.name!;
    });
  }

  Future<void> _save() async {
    final analysis = _analysis;
    if (analysis == null || _category.isEmpty) return;

    setState(() => _saving = true);
    final provider = context.read<ClothingProvider>();

    final created = await provider.createFromAnalysis(
      analysis: analysis,
      category: _category,
      mainCategory: _mainCategory,
      season: joinSeasons(_seasons),
      hue: _pickedColor?.hue,
      saturation: _pickedColor?.saturation,
      lightness: _pickedColor?.lightness,
      colorName: _colorNameCtrl.text.trim().isEmpty
          ? null
          : _colorNameCtrl.text.trim(),
      pattern: _pattern,
      patternScale: _patternScale,
      isDirty: _isDirty,
      needsIroning: _needsIroning,
      rainSensitive: _rainSensitive,
      isIroned: _isIroned,
    );

    if (!mounted) return;
    setState(() => _saving = false);

    if (created != null) {
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Eklendi: ${categoryLabel(created.category)}')),
      );
    } else {
      _snack(provider.error ?? 'Kaydedilemedi');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Yeni kıyafet')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _PhotoBox(
            previewBytes: _previewBytes,
            previewUrl: _analysis?.previewUrlFor(ApiClient.baseUrl),
            analyzing: _analyzing,
            onPickCamera: () => _pickImage(ImageSource.camera),
            onPickGallery: () => _pickImage(ImageSource.gallery),
            onClear: _reset,
          ),
          if (_previewBytes == null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _openOutfitPhoto,
              icon: const Icon(Icons.accessibility_new),
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              label: const Text(
                'Boydan fotoğraftan birden çok parça ekle',
                textAlign: TextAlign.center,
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (_picked != null && !_analyzing && _analysis == null)
            OutlinedButton.icon(
              onPressed: _analyze,
              icon: const Icon(Icons.refresh),
              label: const Text('Analizi tekrar dene'),
            ),
          if (_analysis != null) ..._buildForm(_analysis!),
        ],
      ),
    );
  }

  /// Ana kategori değişince alt tür, o kategorideki ilk CLIP adayına
  /// (yoksa ilk alt türe) geçer.
  void _selectMain(String main, AnalysisResult analysis) {
    final subtypes = subtypesOf(main);
    if (subtypes.isEmpty) return;
    String next = subtypes.first;
    for (final c in analysis.candidates) {
      if (subtypes.contains(c.category)) {
        next = c.category;
        break;
      }
    }
    setState(() {
      _mainCategory = main;
      _category = next;
      _applyCategoryDefaults(next);
    });
  }

  List<Widget> _buildCategoryPicker(AnalysisResult analysis) {
    final mainPercent = {
      for (final m in analysis.mainCandidates) m.mainCategory: m.percent,
    };
    final subtypes = subtypesOf(_mainCategory);
    // CLIP'in aday alt türleri önde (yüzdesiyle), kalanlar tanım sırasıyla.
    final candidatePercent = <String, double>{
      for (final c in analysis.candidates)
        if (subtypes.contains(c.category)) c.category: c.percent,
    };
    final ordered = [
      ...candidatePercent.keys,
      ...subtypes.where((s) => !candidatePercent.containsKey(s)),
    ];
    final textTheme = Theme.of(context).textTheme;
    final confidence = analysis.categoryConfidence;
    final unsure = _category.isEmpty ||
        (confidence != null && confidence < kLowCategoryConfidence);
    return [
      if (unsure) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.colors.warningSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.colors.warning.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Icon(Icons.help_outline, color: context.colors.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _category.isEmpty
                      ? 'Kıyafet türünü tanıyamadım. Lütfen aşağıdan seç.'
                      : 'Türden emin değilim. Lütfen seçimi kontrol et.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      Text('Ana kategori', style: textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in kMainCategories.entries)
            if (subtypesOf(e.key).isNotEmpty)
              ChoiceChip(
                label: Text(mainPercent[e.key] != null
                    ? '${e.value} %${mainPercent[e.key]!.toStringAsFixed(0)}'
                    : e.value),
                selected: _mainCategory == e.key,
                onSelected: (_) => _selectMain(e.key, analysis),
              ),
        ],
      ),
      const SizedBox(height: 16),
      Text('Tür', style: textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in ordered)
            ChoiceChip(
              avatar: candidatePercent.containsKey(s)
                  ? const Icon(Icons.auto_awesome, size: 16)
                  : null,
              label: Text(candidatePercent[s] != null
                  ? '${categoryLabel(s)} %${candidatePercent[s]!.toStringAsFixed(0)}'
                  : categoryLabel(s)),
              selected: _category == s,
              onSelected: (_) => _setCategory(s),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _pickAnyCategory,
          icon: const Icon(Icons.manage_search, size: 20),
          label: const Text('Aradığın tür yok mu? Tüm türlerden seç'),
        ),
      ),
    ];
  }

  /// Model adaylarından bağımsız: tüm türler listesinden seçim.
  Future<void> _pickAnyCategory() async {
    final picked = await showCategoryPickerSheet(
      context,
      selected: _category.isEmpty ? null : _category,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _category = picked;
      _mainCategory = mainOf(picked);
      _applyCategoryDefaults(picked);
    });
  }

  List<Widget> _buildForm(AnalysisResult analysis) {
    final color = _pickedColor?.color ?? analysis.color;
    return [
      ..._buildCategoryPicker(analysis),
      const SizedBox(height: 20),
      SeasonChips(
        selected: _seasons,
        onChanged: (v) => setState(() {
          _seasons = v;
          _seasonsTouched = true;
        }),
      ),
      const SizedBox(height: 20),
      ColorPickerRow(
        color: color,
        nameController: _colorNameCtrl,
        onPick: _pickColor,
      ),
      const SizedBox(height: 12),
      if (analysis.palette.isNotEmpty) ...[
        Text('Renk paleti', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in analysis.palette)
              _PaletteChip(entry: p, dominant: p == analysis.palette.first),
          ],
        ),
        const SizedBox(height: 20),
      ],
      DropdownButtonFormField<String>(
        style: Theme.of(context).textTheme.bodyLarge,
        key: ValueKey('pattern-$_pattern'),
        initialValue: _pattern,
        decoration: InputDecoration(
          labelText: 'Desen',
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.texture_outlined),
          helperText: analysis.patternConfidence == null
              ? null
              : 'Tahmin güveni: %${(analysis.patternConfidence! * 100).round()}',
        ),
        items: [
          for (final e in kPatternLabels.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _pattern = v),
      ),
      if (const {'cizgili', 'ekose', 'puantiyeli'}.contains(_pattern)) ...[
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          style: Theme.of(context).textTheme.bodyLarge,
          key: ValueKey('scale-$_patternScale'),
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
          onChanged: (v) => setState(() => _patternScale = v),
        ),
      ],
      const SizedBox(height: 12),
      SwitchListTile(
        value: _isDirty,
        onChanged: (v) => setState(() => _isDirty = v),
        title: const Text('Kirli'),
        secondary: const Icon(Icons.local_laundry_service_outlined),
      ),
      SwitchListTile(
        value: _needsIroning,
        onChanged: (v) => setState(() {
          _needsIroning = v;
          _flagsTouched = true;
        }),
        title: const Text('Ütü gerekiyor'),
        secondary: const Icon(Icons.iron_outlined),
      ),
      if (_needsIroning)
        SwitchListTile(
          value: _isIroned,
          onChanged: (v) => setState(() {
            _isIroned = v;
            _flagsTouched = true;
          }),
          title: const Text('Ütülendi'),
          secondary: const Icon(Icons.check_circle_outline),
        ),
SwitchListTile(
        value: _rainSensitive,
        onChanged: (v) => setState(() {
          _rainSensitive = v;
          _flagsTouched = true;
        }),
        title: const Text('Yağmura dayanıksız'),
        subtitle: const Text('Süet, keten gibi: yağmur ve karda önerilmez'),
        secondary: const Icon(Icons.umbrella_outlined),
      ),
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed: _saving || _category.isEmpty ? null : _save,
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
        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        child: const Text('Vazgeç'),
      ),
    ];
  }
}

class _PaletteChip extends StatelessWidget {
  const _PaletteChip({required this.entry, this.dominant = false});

  final PaletteEntry entry;
  final bool dominant;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: dominant ? context.colors.primary : context.colors.line,
          width: dominant ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: entry.color,
              shape: BoxShape.circle,
              border: Border.all(color: context.colors.line),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${entry.name ?? ''} %${entry.percent}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _PhotoBox extends StatelessWidget {
  const _PhotoBox({
    required this.previewBytes,
    required this.previewUrl,
    required this.analyzing,
    required this.onPickCamera,
    required this.onPickGallery,
    required this.onClear,
  });

  final Uint8List? previewBytes;
  final String? previewUrl;
  final bool analyzing;
  final VoidCallback onPickCamera;
  final VoidCallback onPickGallery;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 280,
      decoration: BoxDecoration(
        color: previewBytes == null
            ? context.colors.card
            : context.colors.tile,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: previewBytes == null
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined,
                    size: 48, color: context.colors.slate),
                const SizedBox(height: 12),
                const Text('Fotoğraf ekle'),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onPickCamera,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Kamera'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: onPickGallery,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Galeri'),
                    ),
                  ],
                ),
              ],
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                if (previewUrl != null)
                  Image.network(
                    previewUrl!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        Image.memory(previewBytes!, fit: BoxFit.contain),
                  )
                else
                  Image.memory(previewBytes!, fit: BoxFit.contain),
                if (analyzing)
                  Container(
                    color: context.colors.background.withValues(alpha: 0.93),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ThinkingBear(size: 170),
                          SizedBox(height: 6),
                          Text(
                            'Kıyafetini inceliyorum...',
                            style: TextStyle(
                              color: context.colors.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!analyzing)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Material(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                      child: IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: onClear,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}