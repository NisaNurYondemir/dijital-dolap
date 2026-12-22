import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/wear_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/confirm_delete_dialog.dart';
import 'package:dijital_dolap/widgets/score_summary.dart';
import 'package:dijital_dolap/widgets/wardrobe_picker_sheet.dart';
import 'package:dijital_dolap/widgets/wear_photo.dart';

/// Giyim geçmişindeki bir kombinin ayrıntısı: en üstte kombinin giyilmiş
/// (parçalar bir arada) fotoğrafı, altında giyilen parçalar tek tek,
/// kombinin uyum puanları ve modelin yorumları. Kullanıcı fotoğraf ekleyip
/// değiştirebilir, kombine dolaptan parça ekleyip çıkarabilir. Dolaptan
/// sonradan silinen parçalar "kaldırıldı" olarak işaretlenir.
class WearDetailScreen extends StatefulWidget {
  const WearDetailScreen({super.key, required this.entry, this.title});

  final WearEntry entry;
  final String? title;

  @override
  State<WearDetailScreen> createState() => _WearDetailScreenState();
}

class _WearDetailScreenState extends State<WearDetailScreen> {
  WearDetail? _detail;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await WearRepository().getDetail(widget.entry.id);
      if (mounted) setState(() => _detail = d);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// Fotoğraf/parça değişikliğini sunucuya gönderir, ardından ayrıntıyı
  /// (puanlar parçalara göre değiştiği için) yeniler.
  Future<void> _apply(
    Future<WearEntry?> Function(WearProvider wear) call,
    String failMessage,
  ) async {
    final wear = context.read<WearProvider>();
    setState(() => _busy = true);
    final updated = await call(wear);
    if (!mounted) return;
    setState(() => _busy = false);
    if (updated == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(wear.error != null
            ? friendlyError(wear.error)
            : failMessage),
      ));
      return;
    }
    await _load();
  }

  Future<void> _editPhoto(WearEntry entry) async {
    final picked = await pickWearPhoto(context, canDelete: entry.hasPhoto);
    if (picked == null || !mounted) return;
    if (picked.bytes.isEmpty) {
      await _apply((w) => w.deletePhoto(entry.id), 'Fotoğraf kaldırılamadı');
    } else {
      await _apply(
        (w) => w.uploadPhoto(entry.id, picked.bytes, picked.name),
        'Fotoğraf yüklenemedi',
      );
    }
  }

  Future<void> _addPieces(WearEntry entry) async {
    final picked = await showWardrobePickerSheet(
      context,
      excludeIds: {for (final c in entry.clothes) c.id},
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    await _apply(
      (w) => w.addItems(entry.id, [for (final c in picked) c.id]),
      'Parça eklenemedi',
    );
  }

  Future<void> _removePiece(WearEntry entry, ClothingItem item) async {
    final ok = await confirmDelete(
      context,
      title: 'Parçayı çıkar',
      message:
          '${categoryLabel(item.category)} bu kombinden çıkarılsın mı? '
          'Dolabından silinmez.',
    );
    if (!ok || !mounted) return;
    await _apply(
      (w) => w.removeItem(entry.id, item.id),
      'Parça çıkarılamadı',
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final detail = _detail;
    final entry = detail?.entry ?? widget.entry;
    final group =
        context.watch<OccasionProvider>().byId(entry.occasionGroupId);
    final occasion = group?.label ?? entry.occasion;
    final removed = detail?.removedIds ??
        {for (final c in entry.clothes) if (c.isRemoved) c.id};

    final info = <String>[
      ?widget.title,
      ?occasion,
      if (entry.weatherTemp != null)
        '${entry.weatherTemp!.round()}°C'
            '${entry.weatherCondition != null ? ' ${entry.weatherCondition}' : ''}',
      if (entry.comfort != null) entry.comfortLabel,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.outfitName?.isNotEmpty == true
            ? detail!.outfitName!
            : 'Kombin ayrıntısı'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _photoSection(entry),
            const SizedBox(height: 12),
            if (info.isNotEmpty)
              Text(info.join(' · '),
                  style: text.bodyMedium?.copyWith(color: context.colors.slate)),
            if (entry.hasRating) ...[
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 1; i <= 5; i++)
                  Icon(
                    i <= entry.rating!
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 22,
                    color: i <= entry.rating!
                        ? context.colors.accent
                        : context.colors.slate,
                  ),
                const SizedBox(width: 6),
                Text('Senin puanın', style: text.bodySmall),
              ]),
            ],
            if (entry.note?.isNotEmpty == true) ...[
              const SizedBox(height: 6),
              Text('“${entry.note!}”', style: text.bodySmall),
            ],
            const SizedBox(height: 14),
            _card(
              child: detail == null
                  ? (_error != null
                      ? Column(children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                              onPressed: _load,
                              child: const Text('Tekrar dene')),
                        ])
                      : const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                              child:
                                  CircularProgressIndicator(strokeWidth: 2)),
                        ))
                  : detail.score == null
                      ? Text(
                          'Tek parça giyildiği için uyum puanı hesaplanmadı.',
                          style: text.bodySmall)
                      : ScoreSummary(
                          score: detail.score!,
                          colorScore: detail.colorScore,
                          patternScore: detail.patternScore,
                          occasionScore: detail.occasionScore,
                          reasons: detail.reasons,
                          maxReasons: 10,
                        ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text('Giydiğin parçalar (${entry.clothes.length})',
                      style: text.titleMedium),
                ),
                TextButton.icon(
                  key: const Key('wear-detail-add-piece'),
                  onPressed: _busy ? null : () => _addPieces(entry),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Parça ekle'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (final item in entry.clothes)
              _PieceTile(
                item: item,
                removed: removed.contains(item.id),
                extra: entry.isExtra(item.id),
                onRemove: _busy || entry.clothes.length <= 1
                    ? null
                    : () => _removePiece(entry, item),
              ),
          ],
        ),
      ),
    );
  }

  /// Kombinin parçalar bir aradayken çekilmiş fotoğrafı (yoksa ekleme kutusu).
  Widget _photoSection(WearEntry entry) {
    final url = entry.photoUrlFor(ApiClient.baseUrl);
    if (url == null) {
      return AddWearPhotoBox(
        busy: _busy,
        onTap: () => _editPhoto(entry),
      );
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
                loadingBuilder: (_, child, progress) => progress == null
                    ? child
                    : const Center(
                        child: CircularProgressIndicator(strokeWidth: 2)),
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
                onPressed: _busy ? null : () => _editPhoto(entry),
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Değiştir'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.colors.line),
        ),
        child: child,
      );
}

class _PieceTile extends StatelessWidget {
  const _PieceTile({
    required this.item,
    required this.removed,
    this.extra = false,
    this.onRemove,
  });

  final ClothingItem item;
  final bool removed;
  /// Kullanıcının giyerken kombine kendi eklediği parça.
  final bool extra;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final details = [
      if (item.colorName != null) item.colorName!,
      if (item.pattern != null && item.pattern != 'bilinmiyor')
        patternLabel(item.pattern),
      seasonLabel(item.season),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: removed ? context.colors.line.withValues(alpha: 0.35) : context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.line),
      ),
      child: Row(
        children: [
          Opacity(
            opacity: removed ? 0.5 : 1,
            child: ClothingThumb(item: item, width: 72, height: 86),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(categoryLabel(item.category), style: text.titleMedium),
                const SizedBox(height: 2),
                Text(details.join(' · '), style: text.bodySmall),
                if (extra) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.colors.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('Sen ekledin',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: context.colors.ink,
                        )),
                  ),
                ],
                if (removed) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.colors.danger.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.remove_circle_outline,
                            size: 14, color: context.colors.danger),
                        SizedBox(width: 4),
                        Text('Bu parça dolabından kaldırıldı',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: context.colors.danger,
                            )),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Kombinden çıkar',
              onPressed: onRemove,
              icon: Icon(Icons.remove_circle_outline,
                  color: context.colors.slate),
            ),
        ],
      ),
    );
  }
}
