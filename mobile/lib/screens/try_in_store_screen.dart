import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/clothing_repository.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/analysis_result.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/outfit_extras.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/category_picker_sheet.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';

/// Mağazada dene: beğenilen parçanın dolapla uyumunu, parçayı dolaba
/// kaydetmeden gösterir. "Aldım" denirse kaydedilir; vazgeçilirse parça
/// hiçbir yere kaydedilmez ve geçici fotoğrafı sunucudan silinir.
class TryInStoreScreen extends StatefulWidget {
  const TryInStoreScreen({super.key});

  @override
  State<TryInStoreScreen> createState() => _TryInStoreScreenState();
}

class _TryInStoreScreenState extends State<TryInStoreScreen> {
  final _picker = ImagePicker();

  Uint8List? _bytes;
  AnalysisResult? _analysis;
  String _category = '';
  TryItemResult? _result;
  bool _analyzing = false;
  bool _loadingOutfits = false;
  bool _saving = false;
  bool _bought = false;
  String? _error;

  @override
  void dispose() {
    // Alınmadıysa geçici fotoğraf sunucuda bırakılmaz.
    _discard();
    super.dispose();
  }

  void _discard() {
    final analysis = _analysis;
    if (analysis == null || _bought) return;
    _analysis = null;
    ClothingRepository().discardAnalysis(analysis.tempImage).ignore();
  }

  Future<void> _pick(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    _discard(); // önceki denemenin geçici fotoğrafı
    setState(() {
      _bytes = bytes;
      _analysis = null;
      _result = null;
      _error = null;
      _analyzing = true;
    });
    final provider = context.read<ClothingProvider>();
    final analysis = await provider.analyzeImage(bytes, picked.name);
    if (!mounted) return;
    setState(() {
      _analyzing = false;
      _analysis = analysis;
      _error = analysis == null
          ? (provider.error ?? 'Fotoğraf analiz edilemedi')
          : null;
      _category = analysis != null &&
              kCategoryLabels.containsKey(analysis.category)
          ? analysis.category
          : '';
    });
    if (analysis != null && _category.isNotEmpty) await _loadOutfits();
  }

  Future<void> _loadOutfits() async {
    final analysis = _analysis;
    if (analysis == null || _category.isEmpty) return;
    setState(() {
      _loadingOutfits = true;
      _error = null;
    });
    final city = context.read<WeatherProvider>().city;
    try {
      final result = await OutfitRepository().tryItem(
        tempImage: analysis.tempImage,
        category: _category,
        mainCategory: mainOf(_category),
        latitude: city?.latitude,
        longitude: city?.longitude,
        city: city?.name,
      );
      if (!mounted) return;
      setState(() => _result = result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingOutfits = false);
    }
  }

  Future<void> _changeCategory() async {
    final picked = await showCategoryPickerSheet(
      context,
      selected: _category.isEmpty ? null : _category,
    );
    if (picked == null || !mounted) return;
    setState(() => _category = picked);
    await _loadOutfits();
  }

  Future<void> _buy() async {
    final analysis = _analysis;
    if (analysis == null || _category.isEmpty) return;
    setState(() => _saving = true);
    final provider = context.read<ClothingProvider>();
    final flags = categoryFlagDefaults(_category);
    final seasonDefault = categorySeasonDefault(_category);
    final created = await provider.createFromAnalysis(
      analysis: analysis,
      category: _category,
      mainCategory: mainOf(_category),
      season: seasonDefault.isNotEmpty
          ? joinSeasons(seasonDefault)
          : joinSeasons(parseSeasons(analysis.season)),
      colorName: analysis.colorName,
      rainSensitive: flags.rainSensitive,
      needsIroning: flags.needsIroning,
      isIroned: flags.isIroned,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (created == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(provider.error ?? 'Kaydedilemedi')),
      );
      return;
    }
    _bought = true;
    Navigator.of(context).pop(true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Güle güle kullan! ${categoryLabel(_category)} '
            'dolabına eklendi.'),
      ),
    );
  }

  void _giveUp() {
    _discard();
    Navigator.of(context).pop(false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Vazgeçildi; parça kaydedilmedi.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Mağazada dene')),
      bottomNavigationBar: _analysis == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : _giveUp,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        // Dar ekranda ya da büyük yazıda harf alta kaymasın.
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Vazgeçtim', maxLines: 1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed:
                            _saving || _category.isEmpty ? null : _buy,
                        icon: _saving
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: context.colors.slate),
                              )
                            : const Icon(Icons.shopping_bag_outlined),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Aldım, dolabıma ekle', maxLines: 1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (_bytes == null) _intro(theme) else _photo(theme),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(friendlyError(_error),
                style: TextStyle(color: context.colors.danger)),
          ],
          if (_analysis != null) ...[
            const SizedBox(height: 12),
            _categoryRow(theme),
          ],
          if (_loadingOutfits) ...[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 8),
            const Center(child: Text('Dolabınla kombinler kuruluyor…')),
          ] else if (result != null) ...[
            const SizedBox(height: 16),
            _summary(theme, result),
            const SizedBox(height: 12),
            for (final o in result.outfits) ...[
              _OutfitTile(outfit: o),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _intro(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.line),
      ),
      child: Column(
        children: [
          Icon(Icons.storefront_outlined,
              size: 44, color: context.colors.slate),
          const SizedBox(height: 10),
          Text('Beğendin ama dolabınla uyar mı?',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text(
            'Parçanın fotoğrafını çek; dolabına kaydetmeden onunla '
            'kurabileceğin kombinleri ve uyum puanını göstereyim. Alırsan '
            '"Aldım" de, dolabına ekleyeyim. Vazgeçersen hiçbir yere '
            'kaydedilmez.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Fotoğraf çek'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galeri'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _photo(ThemeData theme) {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(_bytes!, fit: BoxFit.contain),
          if (_analyzing)
            Container(
              color: Colors.black45,
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 12),
                    Text('Analiz ediliyor...',
                        style: TextStyle(color: Colors.white)),
                  ],
                ),
              ),
            )
          else
            Positioned(
              right: 8,
              top: 8,
              child: Material(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
                child: IconButton(
                  tooltip: 'Başka fotoğraf',
                  icon: const Icon(Icons.refresh, color: Colors.white),
                  onPressed: () => _pick(ImageSource.camera),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _categoryRow(ThemeData theme) {
    final analysis = _analysis!;
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: analysis.color ?? context.colors.line,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.line),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _category.isEmpty
                ? 'Türünü tanıyamadım, lütfen seç'
                : [categoryLabel(_category), ?analysis.colorName].join(' · '),
            style: theme.textTheme.titleMedium,
          ),
        ),
        TextButton.icon(
          onPressed: _changeCategory,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(_category.isEmpty ? 'Tür seç' : 'Değiştir'),
        ),
      ],
    );
  }

  Widget _summary(ThemeData theme, TryItemResult result) {
    final pct = result.percent;
    final color = result.compatibility >= 0.7
        ? context.colors.success
        : result.compatibility >= 0.5
            ? context.colors.warning
            : context.colors.danger;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '%$pct',
                style: TextStyle(
                    color: color, fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.verdict,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: color, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  result.outfits.isEmpty
                      ? 'Kombin bulunamadı'
                      : '${result.outfits.length} kombin · dolabındaki '
                          '${result.matchingCount} parçayla iyi gidiyor',
                  style: theme.textTheme.bodySmall,
                ),
                for (final tip in result.tips)
                  Text(tip, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutfitTile extends StatelessWidget {
  const _OutfitTile({required this.outfit});

  final Outfit outfit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: outfit.clothes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final item = outfit.clothes[i];
                final isNew = item.id == 0;
                return Stack(
                  children: [
                    ClothingThumb(item: item, width: 74, height: 92),
                    if (isNew)
                      Positioned(
                        left: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: context.colors.primary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Yeni',
                            style: TextStyle(
                                color: context.colors.onPrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${outfit.scoreBadgeLabel}  ${outfit.scoreLabel}',
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (outfit.reasons.isNotEmpty)
            Text(
              outfit.reasons.take(2).join(' · '),
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
