import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/clothing_repository.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/analysis_result.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/outfit_score.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/category_picker_sheet.dart';
import 'package:dijital_dolap/widgets/clothing_fields.dart';
import 'package:dijital_dolap/widgets/thinking_bear.dart';

/// Boydan / kombin fotoğrafı: fotoğraftaki kazak, pantolon, atkı, ayakkabı
/// gibi parçalar ayrı ayrı bulunur. Her parçanın türü, mevsimi, rengi,
/// deseni ve bayrakları kaydetmeden önce düzenlenebilir. Parçaların kombin
/// olarak uyum puanı gösterilir; istenirse kombin de kaydedilir.
/// Seçilmeyenler hiçbir yere kaydedilmez.
class OutfitPhotoScreen extends StatefulWidget {
  const OutfitPhotoScreen({super.key});

  @override
  State<OutfitPhotoScreen> createState() => _OutfitPhotoScreenState();
}

class _DetectedPart {
  _DetectedPart(this.partLabel, this.analysis) {
    category = kCategoryLabels.containsKey(analysis.category) ? analysis.category : '';
    seasons = parseSeasons(analysis.season);
    colorName = analysis.colorName;
    pattern = analysis.pattern;
    patternScale = analysis.patternScale;
    if (category.isNotEmpty) applyDefaults();
  }

  final String partLabel;
  final AnalysisResult analysis;
  late String category;
  Set<String> seasons = {};
  String? colorName;
  PickedColor? picked;
  String? pattern;
  String? patternScale;
  bool rainSensitive = false;
  bool needsIroning = false;
  bool isIroned = false;
  bool isDirty = false;
  bool seasonsTouched = false;
  bool flagsTouched = false;

  bool selected = true;
  bool saved = false;
  int? savedId;

  bool get ready => selected && category.isNotEmpty;

  void setCategory(String value) {
    category = value;
    applyDefaults();
  }

  /// Kategoriye göre otomatik değerler (elle değiştirilmediyse).
  void applyDefaults() {
    if (!seasonsTouched) {
      final d = categorySeasonDefault(category);
      seasons = d.isNotEmpty ? d : parseSeasons(analysis.season);
    }
    if (!flagsTouched) {
      final f = categoryFlagDefaults(category);
      rainSensitive = f.rainSensitive;
      needsIroning = f.needsIroning;
      isIroned = f.isIroned;
    }
  }

  Color? get color => picked?.color ?? analysis.color;

  Map<String, dynamic> draftJson() => {
        'temp_image': analysis.tempImage,
        'category': category,
        'main_category': mainOf(category),
        if (picked != null) ...{
          'hue': picked!.hue,
          'saturation': picked!.saturation,
          'lightness': picked!.lightness,
        },
        'color_name': ?colorName,
        'pattern': ?pattern,
      };
}

class _OutfitPhotoScreenState extends State<OutfitPhotoScreen> {
  final _picker = ImagePicker();
  final _repo = ClothingRepository();

  Uint8List? _bytes;
  List<_DetectedPart> _parts = [];
  bool _analyzing = false;
  bool _saving = false;
  String? _error;

  OutfitScore? _score;
  bool _scoring = false;
  int _scoreRequest = 0;

  bool _saveAsOutfit = true;

  /// Yüklenen boydan fotoğraf, kaydedilen kombinin fotoğrafı da olsun mu?
  /// Kombin listede ve ayrıntıda parçalar bir aradayken böyle görünür.
  bool _useAsOutfitPhoto = true;
  String _photoName = 'kombin.jpg';

  /// Kullanıcı bu kombini bugün giydi mi? Varsayılan kapalı: fotoğraf
  /// yüklemek giymek demek değildir, geçmişe yalnızca işaretlenirse eklenir.
  bool _wornToday = false;
  final Set<int> _occasionIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final occasions = context.read<OccasionProvider>();
      if (occasions.groups.isEmpty) occasions.load();
    });
  }

  @override
  void dispose() {
    _discardUnsaved();
    super.dispose();
  }

  void _discardUnsaved() {
    for (final p in _parts) {
      if (!p.saved) _repo.discardAnalysis(p.analysis.tempImage).ignore();
    }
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
    _discardUnsaved();
    setState(() {
      _bytes = bytes;
      _photoName = picked.name;
      _parts = [];
      _score = null;
      _error = null;
      _analyzing = true;
    });
    try {
      final parts = await _repo.analyzeOutfit(bytes, picked.name);
      if (!mounted) return;
      setState(() => _parts = [
            for (final p in parts) _DetectedPart(p.partLabel, p.analysis),
          ]);
      _rescore();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.statusCode == 503
          ? 'Kombin fotoğrafı ayrıştırma sunucuda henüz kurulu değil. '
              'Parçaları tek tek ekleyebilirsin.'
          : e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  /// Seçili parçaların kombin olarak uyum puanı (kaydetmeden).
  Future<void> _rescore() async {
    final parts = _parts.where((p) => p.ready && !p.saved).toList();
    final request = ++_scoreRequest;
    if (parts.length < 2) {
      setState(() {
        _score = null;
        _scoring = false;
      });
      return;
    }
    setState(() => _scoring = true);
    try {
      final score = await OutfitRepository().evaluateDraft(
        [for (final p in parts) p.draftJson()],
        occasionId: _occasionIds.isEmpty ? null : _occasionIds.first,
      );
      if (!mounted || request != _scoreRequest) return;
      setState(() => _score = score);
    } catch (_) {
      if (!mounted || request != _scoreRequest) return;
      setState(() => _score = null);
    } finally {
      if (mounted && request == _scoreRequest) setState(() => _scoring = false);
    }
  }

  Future<void> _editPart(_DetectedPart part) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PartEditorSheet(part: part),
    );
    if (!mounted) return;
    setState(() {});
    _rescore();
  }

  Future<void> _saveSelected() async {
    final todo = _parts.where((p) => p.ready && !p.saved).toList();
    if (todo.isEmpty || _saving) return;
    setState(() => _saving = true);
    final provider = context.read<ClothingProvider>();
    final outfits = context.read<OutfitProvider>();
    final wear = context.read<WearProvider>();

    // Parçalar paralel kaydedilir: sırayla beklemek (parça başına bir istek)
    // sayfanın uzun süre "kaydediliyor" kalmasına yol açıyordu.
    Future<bool> savePart(_DetectedPart part) async {
      final a = part.analysis;
      final created = await provider.createFromAnalysis(
        analysis: a,
        category: part.category,
        mainCategory: mainOf(part.category),
        season: joinSeasons(part.seasons),
        colorName: part.colorName,
        pattern: part.pattern,
        patternScale: part.patternScale,
        isDirty: part.isDirty,
        needsIroning: part.needsIroning,
        isIroned: part.isIroned,
        rainSensitive: part.rainSensitive,
        hue: part.picked?.hue,
        saturation: part.picked?.saturation,
        lightness: part.picked?.lightness,
      );
      if (created == null) return false;
      part.saved = true;
      part.savedId = created.id;
      return true;
    }

    final results = await Future.wait([for (final p in todo) savePart(p)]);
    final ok = results.where((r) => r).length;
    if (!mounted) return;

    var outfitSaved = false;
    bool? photoSaved;
    int? outfitId;
    String? outfitError;
    final ids = [
      for (final p in _parts)
        if (p.saved && p.savedId != null && p.selected) p.savedId!,
    ];
    if (_saveAsOutfit && ok == todo.length && ids.length >= 2) {
      try {
        final outfit = await outfits.saveOutfit(
          ids,
          occasionIds: _occasionIds.toList(),
          fromPhoto: true,
        );
        outfitSaved = true;
        outfitId = outfit.id;
        final photo = _bytes;
        if (_useAsOutfitPhoto && photo != null) {
          final withPhoto =
              await outfits.setPhoto(outfit, photo, _photoName);
          photoSaved = withPhoto != null;
        }
      } catch (e) {
        outfitError = friendlyError(e);
      }
    }

    // Yalnızca kullanıcı "bugün giydim" dediyse geçmişe eklenir.
    var wornLogged = false;
    if (_wornToday && ok == todo.length && ids.isNotEmpty) {
      final entry = await wear.log(
        outfitId: outfitId,
        clothingIds: ids,
        occasionGroupId: _occasionIds.isEmpty ? null : _occasionIds.first,
      );
      wornLogged = entry != null;
      // Bugün giydiyse aynı fotoğraf o günün giyim kaydına da eklenir.
      final photo = _bytes;
      if (entry != null &&
          _saveAsOutfit &&
          _useAsOutfitPhoto &&
          photo != null) {
        await wear.uploadPhoto(entry.id, photo, _photoName);
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final messenger = ScaffoldMessenger.of(context);
    if (ok == todo.length) {
      Navigator.of(context).pop(true);
      final msg = StringBuffer(outfitSaved
          ? photoSaved == false
              ? '$ok parça dolabına eklendi, kombin kaydedildi '
                  '(fotoğrafı kaydedilemedi, kombin ayrıntısından ekleyebilirsin)'
              : '$ok parça dolabına eklendi, kombin de kaydedildi'
          : outfitError != null
              ? '$ok parça eklendi; kombin kaydedilemedi: $outfitError'
              : '$ok parça dolabına eklendi');
      if (_wornToday) {
        msg.write(wornLogged
            ? '. Bugün giydiklerine eklendi.'
            : '. Giyim geçmişine eklenemedi, Geçmiş sekmesinden ekleyebilirsin.');
      }
      messenger.showSnackBar(SnackBar(content: Text(msg.toString())));
    } else {
      messenger.showSnackBar(SnackBar(
        content: Text('$ok/${todo.length} parça kaydedildi. '
            '${provider.error ?? ''}'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = _parts.where((p) => p.ready && !p.saved).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Kombin fotoğrafından ekle')),
      bottomNavigationBar: _parts.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _saving || ready == 0 ? null : _saveSelected,
                  icon: _saving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: context.colors.slate),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saveAsOutfit && ready >= 2
                      ? 'Parçaları ve kombini kaydet ($ready)'
                      : 'Seçilenleri kaydet ($ready)'),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _photoBox(theme),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: context.colors.danger)),
          ],
          if (_parts.isNotEmpty) ...[
            const SizedBox(height: 16),
            _scoreCard(theme),
            const SizedBox(height: 16),
            Text('${_parts.length} parça buldum', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Kaydetmek istemediklerinin işaretini kaldır. Bir parçaya '
              'dokunarak türünü, mevsimini, rengini ve diğer bilgilerini '
              'kaydetmeden önce düzenleyebilirsin.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final part in _parts) _partTile(theme, part),
            const SizedBox(height: 8),
            _outfitOptions(theme),
          ],
        ],
      ),
    );
  }

  Widget _scoreCard(ThemeData theme) {
    final score = _score;
    final count = _parts.where((p) => p.ready && !p.saved).length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.line),
      ),
      child: count < 2
          ? const Text('Kombin puanı için en az iki parça seç.')
          : _scoring && score == null
              ? const Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('Kombin puanlanıyor...'),
                  ],
                )
              : score == null
                  ? const Text('Kombin puanı hesaplanamadı.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.auto_awesome, color: context.colors.ink),
                            const SizedBox(width: 8),
                            Text(
                              '${score.percentLabel} · ${score.levelLabel}',
                              style: theme.textTheme.titleMedium,
                            ),
                            if (_scoring) ...[
                              const SizedBox(width: 8),
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(score.breakdown, style: theme.textTheme.bodySmall),
                        for (final r in score.reasons.take(4))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('• $r', style: theme.textTheme.bodySmall),
                          ),
                      ],
                    ),
    );
  }

  Widget _outfitOptions(ThemeData theme) {
    final groups = context.watch<OccasionProvider>().groups;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            value: _saveAsOutfit,
            onChanged: (v) => setState(() => _saveAsOutfit = v),
            title: const Text('Bu parçaları kombin olarak da kaydet'),
            subtitle: const Text('Kombinlerim listesine eklenir'),
            secondary: const Icon(Icons.style_outlined),
          ),
          if (_saveAsOutfit)
            SwitchListTile(
              key: const Key('use-as-outfit-photo'),
              value: _useAsOutfitPhoto,
              onChanged: (v) => setState(() => _useAsOutfitPhoto = v),
              title: const Text('Bu fotoğrafı kombin fotoğrafı yap'),
              subtitle: const Text(
                  'Kombin, parçalar bir aradayken bu fotoğrafla görünür'),
              secondary: const Icon(Icons.photo_outlined),
            ),
          SwitchListTile(
            value: _wornToday,
            onChanged: (v) => setState(() => _wornToday = v),
            title: const Text('Bu kombini bugün giydim'),
            subtitle: Text(_wornToday
                ? 'Bugünün giyim geçmişine eklenecek'
                : 'Sadece dolaba eklenir, giyim geçmişine yazılmaz'),
            secondary: const Icon(Icons.today_outlined),
          ),
          if (_saveAsOutfit && groups.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Amaç / ortam (birden fazla seçebilirsin)',
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final g in groups)
                        FilterChip(
                          label: Text(g.label),
                          selected: _occasionIds.contains(g.id),
                          onSelected: (v) {
                            setState(() => v
                                ? _occasionIds.add(g.id)
                                : _occasionIds.remove(g.id));
                            _rescore();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _photoBox(ThemeData theme) {
    return Container(
      height: _bytes == null ? null : 260,
      padding: _bytes == null ? const EdgeInsets.all(18) : null,
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: _bytes == null
          ? Column(
              children: [
                Icon(Icons.accessibility_new,
                    size: 44, color: context.colors.slate),
                const SizedBox(height: 10),
                Text('Boydan bir fotoğraf seç',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                const Text(
                  'Üstündeki kazak, pantolon, atkı, ayakkabı gibi parçaları '
                  'ayrı ayrı bulup dolabına ekleyebilirim. Üst üste giyilen '
                  'parçalar (ör. mont ve altındaki kazak) tek parça '
                  'görünebilir.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Kamera'),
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
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(_bytes!, fit: BoxFit.contain),
                if (_analyzing)
                  Container(
                    color: context.colors.background.withValues(alpha: 0.93),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ThinkingBear(size: 150),
                          SizedBox(height: 6),
                          Text(
                            'Parçaları ayırıyorum...',
                            style: TextStyle(
                              color: context.colors.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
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
                        onPressed: () => _pick(ImageSource.gallery),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _partTile(ThemeData theme, _DetectedPart part) {
    final a = part.analysis;
    final flags = <String>[
      if (part.rainSensitive) 'yağmura dayanıksız',
      if (part.needsIroning) part.isIroned ? 'ütülü' : 'ütü gerekiyor',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: part.selected && !part.saved ? context.colors.primary : context.colors.line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: part.saved ? null : () => _editPart(part),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Checkbox(
                value: part.saved || part.selected,
                onChanged: part.saved
                    ? null
                    : (v) {
                        setState(() => part.selected = v ?? false);
                        _rescore();
                      },
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  color: context.colors.tile,
                  width: 64,
                  height: 76,
                  child: Image.network(
                    a.previewUrlFor(ApiClient.baseUrl),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Container(color: part.color),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(part.partLabel, style: theme.textTheme.bodySmall),
                    Row(
                      children: [
                        if (part.color != null)
                          Container(
                            width: 12,
                            height: 12,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: part.color,
                              shape: BoxShape.circle,
                              border: Border.all(color: context.colors.line),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            part.category.isEmpty
                                ? 'Tür seç'
                                : [categoryLabel(part.category), ?part.colorName]
                                    .join(' · '),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      [seasonLabel(joinSeasons(part.seasons)), ...flags].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (part.saved)
                      Text('Kaydedildi',
                          style: TextStyle(color: context.colors.success)),
                  ],
                ),
              ),
              if (!part.saved)
                Icon(Icons.edit_outlined, color: context.colors.slate),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bir parçanın tüm bilgilerini kaydetmeden önce düzenleme.
class _PartEditorSheet extends StatefulWidget {
  const _PartEditorSheet({required this.part});

  final _DetectedPart part;

  @override
  State<_PartEditorSheet> createState() => _PartEditorSheetState();
}

class _PartEditorSheetState extends State<_PartEditorSheet> {
  late final TextEditingController _colorName =
      TextEditingController(text: widget.part.colorName ?? '');

  _DetectedPart get p => widget.part;

  @override
  void dispose() {
    final name = _colorName.text.trim();
    p.colorName = name.isEmpty ? null : name;
    _colorName.dispose();
    super.dispose();
  }

  Future<void> _pickCategory() async {
    final picked = await showCategoryPickerSheet(
      context,
      selected: p.category.isEmpty ? null : p.category,
    );
    if (picked == null || !mounted) return;
    setState(() {
      p.setCategory(picked);
      p.selected = true;
    });
  }

  Future<void> _pickColor() async {
    final picked = await pickColorFromImage(
      context,
      NetworkImage(p.analysis.previewUrlFor(ApiClient.baseUrl)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      p.picked = picked;
      if (picked.name != null) _colorName.text = picked.name!;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final candidates = [
      for (final c in p.analysis.candidates)
        if (kCategoryLabels.containsKey(c.category)) c,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  color: context.colors.tile,
                  width: 72,
                  height: 86,
                  child: Image.network(
                    p.analysis.previewUrlFor(ApiClient.baseUrl),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(p.partLabel, style: theme.textTheme.titleLarge),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Tür', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in candidates)
                ChoiceChip(
                  avatar: const Icon(Icons.auto_awesome, size: 16),
                  label: Text('${categoryLabel(c.category)} %${c.percent.toStringAsFixed(0)}'),
                  selected: p.category == c.category,
                  onSelected: (_) => setState(() => p.setCategory(c.category)),
                ),
              if (p.category.isNotEmpty &&
                  !candidates.any((c) => c.category == p.category))
                ChoiceChip(
                  label: Text(categoryLabel(p.category)),
                  selected: true,
                  onSelected: (_) {},
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _pickCategory,
              icon: const Icon(Icons.manage_search, size: 20),
              label: const Text('Tüm türlerden seç'),
            ),
          ),
          const SizedBox(height: 8),
          SeasonChips(
            selected: p.seasons,
            onChanged: (v) => setState(() {
              p.seasons = v;
              p.seasonsTouched = true;
            }),
          ),
          const SizedBox(height: 16),
          ColorPickerRow(
            color: p.color,
            nameController: _colorName,
            onPick: _pickColor,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            style: Theme.of(context).textTheme.bodyLarge,
            key: ValueKey('pattern-${p.pattern}'),
            initialValue: kPatternLabels.containsKey(p.pattern) ? p.pattern : null,
            decoration: const InputDecoration(
              labelText: 'Desen',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.texture_outlined),
            ),
            items: [
              for (final e in kPatternLabels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => p.pattern = v),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: p.isDirty,
            onChanged: (v) => setState(() => p.isDirty = v),
            title: const Text('Kirli'),
            secondary: const Icon(Icons.local_laundry_service_outlined),
          ),
          SwitchListTile(
            value: p.needsIroning,
            onChanged: (v) => setState(() {
              p.needsIroning = v;
              p.flagsTouched = true;
            }),
            title: const Text('Ütü gerekiyor'),
            secondary: const Icon(Icons.iron_outlined),
          ),
          if (p.needsIroning)
            SwitchListTile(
              value: p.isIroned,
              onChanged: (v) => setState(() {
                p.isIroned = v;
                p.flagsTouched = true;
              }),
              title: const Text('Ütülendi'),
              secondary: const Icon(Icons.check_circle_outline),
            ),
          SwitchListTile(
            value: p.rainSensitive,
            onChanged: (v) => setState(() {
              p.rainSensitive = v;
              p.flagsTouched = true;
            }),
            title: const Text('Yağmura dayanıksız'),
            subtitle: const Text('Süet, keten gibi: yağmur ve karda önerilmez'),
            secondary: const Icon(Icons.umbrella_outlined),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }
}
