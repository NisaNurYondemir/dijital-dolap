import 'package:flutter/material.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/app_refresh.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/outfit_board.dart';
import 'package:dijital_dolap/widgets/outfit_feedback_buttons.dart';
import 'package:dijital_dolap/widgets/wear_action.dart';
import 'package:dijital_dolap/widgets/wear_photo.dart';

/// Bir kombinin detay sayfası: görseller, isim/açıklama, skor, amaç
/// grupları ve giyim geçmişi (tarih, puan, sıcaklık hissi, hava).
///
/// Kaydedilmemiş öneriler de açılabilir; onlarda geçmiş yerine
/// "kaydet" ipucu gösterilir.
class OutfitDetailScreen extends StatefulWidget {
  const OutfitDetailScreen({super.key, required this.outfit});

  final Outfit outfit;

  @override
  State<OutfitDetailScreen> createState() => _OutfitDetailScreenState();
}

class _OutfitDetailScreenState extends State<OutfitDetailScreen> {
  List<WearEntry>? _history;
  String? _error;

  late Outfit _outfit = widget.outfit;

  bool get _saved => _outfit.id != null;
  bool _photoBusy = false;

  /// Kombin fotoğrafını ekler, değiştirir veya kaldırır.
  Future<void> _editPhoto() async {
    final picked = await pickWearPhoto(context, canDelete: _outfit.hasPhoto);
    if (picked == null || !mounted) return;
    final provider = context.read<OutfitProvider>();
    setState(() => _photoBusy = true);
    final updated = await provider.setPhoto(_outfit, picked.bytes, picked.name);
    if (!mounted) return;
    setState(() {
      _photoBusy = false;
      if (updated != null) _outfit = updated;
    });
    if (updated == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(provider.error ?? 'Fotoğraf kaydedilemedi'),
      ));
    }
  }

  /// Kaydedilmiş kombinin parçalar bir aradayken fotoğrafı (yoksa ekleme kutusu).
  Widget _photoSection() {
    final url = _outfit.photoUrlFor(ApiClient.baseUrl);
    if (url == null) {
      return AddWearPhotoBox(busy: _photoBusy, onTap: _editPhoto);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () => openWearPhoto(context, url),
              child: Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: context.colors.line,
                  child: const Icon(Icons.broken_image_outlined,
                      color: Colors.white70, size: 40),
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: FilledButton.tonalIcon(
                onPressed: _photoBusy ? null : _editPhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Değiştir'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_saved) _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final res = await OutfitRepository().getHistory(_outfit.id!);
      if (!mounted) return;
      setState(() => _history = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e.toString()));
    }
  }

  Future<void> _editDetails() async {
    final nameCtrl = TextEditingController(text: _outfit.name ?? '');
    final descCtrl = TextEditingController(text: _outfit.description ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kombini düzenle'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Kombin adı (isteğe bağlı)',
                hintText: 'Örn. Hafta içi okul',
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: descCtrl,
              maxLength: 300,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Açıklama (isteğe bağlı)',
                hintText: 'Örn. Soğuk günler için montla iyi gider',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final updated = await context.read<OutfitProvider>().updateDetails(
          _outfit,
          name: nameCtrl.text.trim(),
          description: descCtrl.text.trim(),
        );
    if (!mounted) return;
    setState(() => _outfit = updated);
  }

  /// İleri tarihli bir takvim etkinliği için kombini ayırır / ayırmayı kaldırır.
  Future<void> _reserve() async {
    final calendar = context.read<CalendarProvider>();
    if (calendar.events.isEmpty) await calendar.loadAll();
    if (!mounted) return;
    final picked = await pickReservationEvent(
      context,
      events: [
        for (final e in calendar.events)
          if (e.id != null) (id: e.id!, title: e.title, date: e.eventDate),
      ],
      currentId: _outfit.reservedEvent?.id,
    );
    if (picked == null || !mounted) return;
    final provider = context.read<OutfitProvider>();
    final updated =
        await provider.setReservation(_outfit, picked == 0 ? null : picked);
    if (!mounted) return;
    if (updated == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyError(provider.error ?? 'Kaydedilemedi')),
      ));
      return;
    }
    setState(() => _outfit = updated);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(updated.reservedEvent != null
          ? 'Kombin ${updated.reservedEvent!.message}'
          : 'Ayırma kaldırıldı'),
    ));
  }

  Future<void> _worn() async {
    final entry = await wearOutfit(context, _outfit);
    if (entry != null && mounted && _saved) _loadHistory();
  }

  /// Beğenilmeyen öneri listelerden kalkar, sayfa kapanır.
  void _onDisliked() {
    context.read<OutfitProvider>().dismissSuggestion([
      for (final c in _outfit.clothes) c.id,
    ]);
    AppRefresh.suggestions.value++;
    Navigator.of(context).pop();
  }

  Future<void> _toggleFavorite() async {
    if (!_saved) return;
    final updated = await context
        .read<OutfitProvider>()
        .toggleFavorite(_outfit);
    if (!mounted) return;
    setState(() => _outfit = updated);
  }

  /// Geçmişin sıcaklık hissi özeti.
  String get _comfortSummary {
    final entries = _history;
    if (entries == null) return '';
    final values = entries
        .map((e) => e.comfort)
        .whereType<int>()
        .toList();
    if (values.isEmpty) return '';
    final avg = values.reduce((a, b) => a + b) / values.length;
    if (avg <= -0.5) return 'Bu kombinde genelde üşüyorsun';
    if (avg >= 0.5) return 'Bu kombinde genelde sıcaklıyorsun';
    return 'Bu kombin genelde tam ayarında';
  }

  double? get _averageRating {
    final entries = _history;
    if (entries == null) return null;
    final rated = entries.where((e) => e.hasRating).toList();
    if (rated.isEmpty) return null;
    final total = rated.fold<int>(0, (sum, e) => sum + e.rating!);
    return total / rated.length;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_outfit.displayName),
        actions: [
          if (_saved)
            IconButton(
              tooltip: 'Etkinlik için ayır',
              icon: Icon(_outfit.reservedEvent != null
                  ? Icons.event_available
                  : Icons.event_outlined),
              onPressed: _reserve,
            ),
          if (_saved)
            IconButton(
              tooltip: 'İsim / açıklama düzenle',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _editDetails,
            ),
          if (_saved)
            IconButton(
              tooltip: _outfit.isFavorite
                  ? 'Favorilerden çıkar'
                  : 'Favorilere ekle',
              icon: Icon(
                _outfit.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: _outfit.isFavorite ? context.colors.danger : context.colors.slate,
              ),
              onPressed: _toggleFavorite,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (_saved) ...[
            _photoSection(),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.colors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.colors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OutfitBoard(items: _outfit.clothes, height: 290),
                const SizedBox(height: 10),
                if (_outfit.reservedEvent != null) ...[
                  ReservedBadge(event: _outfit.reservedEvent!),
                  const SizedBox(height: 8),
                ],
                if (_outfit.scoreLabel.isNotEmpty) ...[
                  Row(
                    children: [
                      if (_outfit.scoreBadgeLabel.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: context.colors.accent.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _outfit.scoreBadgeLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: context.colors.ink,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _outfit.scoreLabel,
                          style: text.bodySmall?.copyWith(
                            color: context.colors.slate,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_outfit.scoreBreakdown.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _outfit.scoreBreakdown,
                        style: text.bodySmall,
                      ),
                    ),
                ],
                if (_outfit.groups.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final group in _outfit.groups)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: group.color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            group.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: context.colors.ink,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (_outfit.reasons.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final reason in _outfit.reasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 14,
                            color: context.colors.slate,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              reason,
                              style: text.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (_outfit.description?.isNotEmpty == true) ...[
                  const SizedBox(height: 10),
                  Text(
                    _outfit.description!,
                    style: text.bodySmall?.copyWith(
                      color: context.colors.slate,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _worn,
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text('Giydim'),
                ),
                if (!_saved) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Bu öneri nasıl?',
                          style: text.bodySmall,
                        ),
                      ),
                      OutfitFeedbackButtons(
                        clothingIds: [for (final c in _outfit.clothes) c.id],
                        initiallyLiked: _outfit.liked,
                        onDisliked: _onDisliked,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (!_saved)
            Text(
              _outfit.reservedOutfitId != null
                  ? 'Bu kombin Kombinlerim\'de kayıtlı. Giyim geçmişini oradan '
                      'açınca görürsün.'
                  : 'Bu kombin henüz kaydedilmemiş. "Giydim" ile kaydedebilir veya '
                      'kombinler ekranından kaydedip giyim geçmişini burada izleyebilirsin.',
              style: text.bodySmall?.copyWith(color: context.colors.slate),
            )
          else ...[
            Text('Giyim geçmişi', style: text.titleMedium),
            const SizedBox(height: 4),
            Builder(
              builder: (_) {
                final entries = _history;
                if (entries == null && _error == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                if (_error != null) {
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!,
                        style: TextStyle(color: context.colors.danger)),
                  );
                }
                final summary = <String>[
                  '${entries!.length} giyim',
                  if (_averageRating != null)
                    'ort. ${_averageRating!.toStringAsFixed(1)} puan',
                  if (_comfortSummary.isNotEmpty) _comfortSummary,
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.join(' · '),
                      style: text.bodySmall?.copyWith(color: context.colors.slate),
                    ),
                    const SizedBox(height: 8),
                    if (entries.isEmpty)
                      Text(
                        'Bu kombin henüz giyilmemiş. Giydikçe geçmişi burada '
                        'göreceksin: tarih, verdiğin puan, sıcaklık hissi ve '
                        'o günkü hava.',
                        style: text.bodySmall?.copyWith(color: context.colors.slate),
                      )
                    else
                      for (final entry in entries)
                        _HistoryTile(entry: entry),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry});

  final WearEntry entry;

  String _date(DateTime? value) {
    if (value == null) return 'Tarih yok';
    final local = value.toLocal();
    return '${local.day}.${local.month}.${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final parts = <String>[
      if (entry.comfortLabel.isNotEmpty)
        '${entry.comfortEmoji} ${entry.comfortLabel}',
      if (entry.weatherTemp != null)
        '${entry.weatherTemp!.round()}°C'
            '${entry.weatherCondition != null ? ' ${entry.weatherCondition}' : ''}',
      if (entry.occasion?.isNotEmpty == true) entry.occasion!,
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _date(entry.wornAt),
                  style: text.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (parts.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    parts.join(' · '),
                    style: text.bodySmall?.copyWith(color: context.colors.slate),
                  ),
                ],
                if (entry.note?.isNotEmpty == true) ...[
                  const SizedBox(height: 3),
                  Text(
                    '“${entry.note}”',
                    style: text.bodySmall?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: context.colors.ink,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (entry.hasRating)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: 18,
                  color: context.colors.accent,
                ),
                Text(
                  '${entry.rating}',
                  style: text.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
