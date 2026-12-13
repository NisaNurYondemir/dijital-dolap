import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/clothing_repository.dart';
import 'package:dijital_dolap/models/analysis_result.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/category_picker_sheet.dart';

/// Boydan / kombin fotoğrafı: fotoğraftaki kazak, pantolon, atkı, ayakkabı
/// gibi parçalar ayrı ayrı bulunur; kullanıcı istediklerini tek seferde
/// dolabına kaydeder. Seçilmeyenler hiçbir yere kaydedilmez.
class OutfitPhotoScreen extends StatefulWidget {
  const OutfitPhotoScreen({super.key});

  @override
  State<OutfitPhotoScreen> createState() => _OutfitPhotoScreenState();
}

class _DetectedPart {
  _DetectedPart(this.partLabel, this.analysis)
      : category = kCategoryLabels.containsKey(analysis.category)
            ? analysis.category
            : '';

  final String partLabel;
  final AnalysisResult analysis;
  String category;
  bool selected = true;
  bool saved = false;
}

class _OutfitPhotoScreenState extends State<OutfitPhotoScreen> {
  final _picker = ImagePicker();
  final _repo = ClothingRepository();

  Uint8List? _bytes;
  List<_DetectedPart> _parts = [];
  bool _analyzing = false;
  bool _saving = false;
  String? _error;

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
      _parts = [];
      _error = null;
      _analyzing = true;
    });
    try {
      final parts = await _repo.analyzeOutfit(bytes, picked.name);
      if (!mounted) return;
      setState(() => _parts = [
            for (final p in parts) _DetectedPart(p.partLabel, p.analysis),
          ]);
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

  Future<void> _changeCategory(_DetectedPart part) async {
    final picked = await showCategoryPickerSheet(
      context,
      selected: part.category.isEmpty ? null : part.category,
    );
    if (picked == null || !mounted) return;
    setState(() {
      part.category = picked;
      part.selected = true;
    });
  }

  Future<void> _saveSelected() async {
    final todo = _parts
        .where((p) => p.selected && !p.saved && p.category.isNotEmpty)
        .toList();
    if (todo.isEmpty) return;
    setState(() => _saving = true);
    final provider = context.read<ClothingProvider>();
    var ok = 0;
    for (final part in todo) {
      final a = part.analysis;
      final created = await provider.createFromAnalysis(
        analysis: a,
        category: part.category,
        mainCategory: mainOf(part.category),
        season: kSeasonLabels.containsKey(a.season) ? a.season : 'tum',
        colorName: a.colorName,
      );
      if (created != null) {
        part.saved = true;
        ok++;
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final messenger = ScaffoldMessenger.of(context);
    if (ok == todo.length) {
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(content: Text('$ok parça dolabına eklendi')),
      );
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
    final ready = _parts
        .where((p) => p.selected && !p.saved && p.category.isNotEmpty)
        .length;
    return Scaffold(
      backgroundColor: AppColors.chalk,
      appBar: AppBar(title: const Text('Kombin fotoğrafından ekle')),
      bottomNavigationBar: _parts.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _saving || ready == 0 ? null : _saveSelected,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text('Seçilenleri kaydet ($ready)'),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _photoBox(theme),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          ],
          if (_parts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('${_parts.length} parça buldum', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Kaydetmek istemediklerinin işaretini kaldır; türü yanlışsa '
              'dokunup değiştir.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final part in _parts) _partTile(theme, part),
          ],
        ],
      ),
    );
  }

  Widget _photoBox(ThemeData theme) {
    return Container(
      height: _bytes == null ? null : 260,
      padding: _bytes == null ? const EdgeInsets.all(18) : null,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: _bytes == null
          ? Column(
              children: [
                const Icon(Icons.accessibility_new,
                    size: 44, color: AppColors.slate),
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
                    color: Colors.black45,
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Colors.white),
                          SizedBox(height: 12),
                          Text('Parçalar ayrıştırılıyor...',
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
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: part.selected && !part.saved ? AppColors.ink : AppColors.line,
        ),
      ),
      child: Row(
        children: [
          Checkbox(
            value: part.saved || part.selected,
            onChanged: part.saved
                ? null
                : (v) => setState(() => part.selected = v ?? false),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 64,
              height: 76,
              child: Image.network(
                a.previewUrlFor(ApiClient.baseUrl),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(color: a.color),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(part.partLabel, style: theme.textTheme.bodySmall),
                Text(
                  part.category.isEmpty
                      ? 'Tür seç'
                      : [categoryLabel(part.category), ?a.colorName].join(' · '),
                  style: theme.textTheme.titleMedium,
                ),
                if (part.saved)
                  Text('Kaydedildi',
                      style: TextStyle(color: Colors.green.shade700)),
              ],
            ),
          ),
          if (!part.saved)
            IconButton(
              tooltip: 'Türü değiştir',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _changeCategory(part),
            ),
        ],
      ),
    );
  }
}
