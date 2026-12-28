import 'dart:async';

import 'package:flutter/material.dart';
import 'package:dijital_dolap/widgets/category_filter.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/occasion_group.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/outfit_extras.dart';
import 'package:dijital_dolap/models/outfit_score.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/utils/outfit_selection.dart';
import 'package:dijital_dolap/widgets/anchored_sliver.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';

/// Kullanıcının kendi kombinini seçerek oluşturduğu ekran.
///
/// Seçim değiştikçe backend'den canlı uyum puanı alınır; böylece kullanıcı
/// kaydetmeden önce renk/desen ve seçtiyse etkinlik uyumunu görür.
class NewOutfitScreen extends StatefulWidget {
  const NewOutfitScreen({super.key});

  @override
  State<NewOutfitScreen> createState() => _NewOutfitScreenState();
}

class _NewOutfitScreenState extends State<NewOutfitScreen> {
  final Set<int> _selected = <int>{};
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  CategoryFilterValue _filter = const CategoryFilterValue();

  /// Seçilen amaç/ortamlar (seçim sırasıyla). Bir kombin aynı anda hem
  /// günlük hem arkadaş buluşmasına uygun olabilir. Puan ilk seçilene göre.
  final List<int> _occasionIds = <int>[];
  int? get _occasionId => _occasionIds.isEmpty ? null : _occasionIds.first;

  /// İleri tarihli etkinlik için ayırma (isteğe bağlı).
  int? _reservedEventId;
  String? _reservedEventTitle;

  OutfitImprovement? _improvement;
  bool _improveLoading = false;

  OutfitScore? _score;
  bool _scoreLoading = false;
  String? _scoreError;
  bool _saving = false;

  Timer? _debounce;
  int _evalToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final clothing = context.read<ClothingProvider>();
      if (clothing.items.isEmpty) clothing.loadAll();
      final occasions = context.read<OccasionProvider>();
      if (occasions.groups.isEmpty) occasions.load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _toggle(ClothingItem item) {
    if (_selected.contains(item.id)) {
      setState(() => _selected.remove(item.id));
      _scheduleEvaluation();
      return;
    }
    final current = [
      for (final other in context.read<ClothingProvider>().items)
        if (_selected.contains(other.id)) other,
    ];
    final change = selectionChangeFor(item, current);
    if (change.limitMessage != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(change.limitMessage!)));
      return;
    }
    setState(() {
      _selected
        ..removeAll(change.replaced)
        ..add(item.id);
    });
    _scheduleEvaluation();
  }

  void _scheduleEvaluation() {
    _debounce?.cancel();
    if (_selected.length < 2) {
      _evalToken++;
      setState(() {
        _score = null;
        _scoreLoading = false;
        _scoreError = null;
        _improvement = null;
        _improveLoading = false;
      });
      return;
    }
    setState(() {
      _scoreLoading = true;
      _scoreError = null;
    });
    _debounce = Timer(const Duration(milliseconds: 250), _evaluate);
  }

  Future<void> _evaluate() async {
    final ids = _selected.toList();
    if (ids.length < 2) return;
    final token = ++_evalToken;
    final provider = context.read<OutfitProvider>();
    final result = await provider.evaluate(ids, occasionId: _occasionId);
    if (!mounted || token != _evalToken) return;
    setState(() {
      _score = result;
      _scoreLoading = false;
      _scoreError = result == null
          ? friendlyError(provider.error ?? 'Uyum puanı alınamadı')
          : null;
      _improveLoading = result != null;
    });
    if (result != null) await _loadImprovement(ids, token);
  }

  /// "Şu yerine bu" önerileri: uyumsuz ikililer ve dolaptan alternatifler.
  Future<void> _loadImprovement(List<int> ids, int token) async {
    final city = context.read<WeatherProvider>().city;
    OutfitImprovement? result;
    try {
      result = await OutfitRepository().improve(
        ids,
        occasionId: _occasionId,
        latitude: city?.latitude,
        longitude: city?.longitude,
        city: city?.name,
      );
    } catch (_) {
      result = null; // öneri kartı isteğe bağlı; puan yine gösterilir
    }
    if (!mounted || token != _evalToken) return;
    setState(() {
      _improvement = result;
      _improveLoading = false;
    });
  }

  /// Öneriyi uygula: seçimi önerilen kombinle değiştir.
  void _applyAlternative(OutfitAlternative alt) {
    setState(() {
      _selected
        ..clear()
        ..addAll(alt.clothingIds);
    });
    _scheduleEvaluation();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Denendi: ${alt.reason}')),
    );
  }

  Future<void> _pickReservation() async {
    final calendar = context.read<CalendarProvider>();
    if (calendar.events.isEmpty) await calendar.loadAll();
    if (!mounted) return;
    final events = [
      for (final e in calendar.events)
        if (e.id != null) (id: e.id!, title: e.title, date: e.eventDate),
    ];
    final picked = await pickReservationEvent(
      context,
      events: events,
      currentId: _reservedEventId,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _reservedEventId = picked == 0 ? null : picked;
      _reservedEventTitle = picked == 0
          ? null
          : events.firstWhere((e) => e.id == picked).title;
    });
  }

  Future<void> _save() async {
    if (_selected.length < 2 || _saving) return;
    setState(() => _saving = true);
    try {
      final name = _nameCtrl.text.trim();
      final description = _descCtrl.text.trim();
      final created = await context.read<OutfitProvider>().saveOutfit(
            _selected.toList(),
            occasionIds: List<int>.of(_occasionIds),
            reservedEventId: _reservedEventId,
            name: name.isEmpty ? null : name,
            description: description.isEmpty ? null : description,
          );
      if (!mounted) return;
      Navigator.of(context).pop<Outfit>(created);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clothing = context.watch<ClothingProvider>();
    final occasions = context.watch<OccasionProvider>();
    final all = clothing.items;
    final filter = _filter.normalize(all.map((i) => i.category));
    final shown = all.where((i) => filter.matches(i.category)).toList();

    final byId = {for (final item in all) item.id: item};
    final selectedItems = [
      for (final id in _selected)
        if (byId[id] != null) byId[id]!,
    ];
    final ownsShoes = all.any((i) => i.effectiveMainCategory == 'ayakkabi');
    final missing = missingPieceMessage(selectedItems, ownsShoes: ownsShoes);
    final hint = missing ??
        (_selected.length < 2
            ? 'Kaydetmek için en az 2 parça seç.'
            : ownsShoes
                ? null
                : 'Ayakkabı eklemedin. Kombin ayakkabısız kaydedilecek.');

    return Scaffold(
      appBar: AppBar(title: const Text('Yeni kombin')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      missing == null && _selected.length >= 2 && !_saving
                          ? _save
                          : null,
                  icon: _saving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.colors.slate,
                          ),
                        )
                      : const Icon(Icons.bookmark_add_outlined, size: 19),
                  label: Text(
                    _saving
                        ? 'Kaydediliyor…'
                        : 'Kombini kaydet (${_selected.length} parça)',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: clothing.loading && all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? _EmptyWardrobe(
                  error: clothing.error,
                  onRetry: () => clothing.loadAll(),
                )
              : CustomScrollView(
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    // Puan, öneriler ve seçilenler parça seçildikçe büyüyüp
                    // küçülür; ekranın üstünde kaldıklarında aşağıdaki
                    // parça listesi yerinden oynamaz.
                    AnchoredSliver(child: _padded(_scoreCard(theme))),
                    AnchoredSliver(
                      child: _selected.length >= 2
                          ? _padded(
                              _improvementCard(theme, byId),
                              top: 12,
                            )
                          : const SizedBox.shrink(),
                    ),
                    AnchoredSliver(
                      child: _padded(
                        _selectedSection(theme, selectedItems),
                        top: 16,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _padded(
                        _detailsSection(theme, occasions.groups),
                        top: 16,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _padded(
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Parçalar',
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            Text(
                              '${shown.length} parça',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                        top: 20,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _padded(
                        CategoryFilter(
                          categories: [for (final i in all) i.category],
                          value: filter,
                          onChanged: (v) => setState(() => _filter = v),
                        ),
                        top: 8,
                      ),
                    ),
                    if (shown.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 34, 16, 48),
                          child: Text(
                            'Bu kategoride parça yok.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                        sliver: SliverGrid.builder(
                          itemCount: shown.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.70,
                          ),
                          itemBuilder: (context, i) {
                            final item = shown[i];
                            return _PickCard(
                              item: item,
                              selected: _selected.contains(item.id),
                              onTap: () => _toggle(item),
                            );
                          },
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _padded(Widget child, {double top = 0}) => Padding(
        padding: EdgeInsets.fromLTRB(16, top, 16, 0),
        child: child,
      );

  Widget _surface({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.line),
      ),
      child: child,
    );
  }

  Widget _scoreCard(ThemeData theme) {
    if (_selected.length < 2) {
      return _surface(
        child: Row(
          children: [
            Icon(Icons.auto_awesome_outlined, color: context.colors.slate),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'İki veya daha fazla parça seç; renk, desen ve etkinlik '
                'uyumunu burada canlı gör.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }
    if (_scoreLoading && _score == null) {
      return _surface(
        child: const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('Uyum puanı hesaplanıyor…'),
          ],
        ),
      );
    }
    if (_scoreError != null) {
      return _surface(
        child: Text(
          friendlyError(_scoreError),
          style: TextStyle(color: context.colors.danger),
        ),
      );
    }
    final score = _score;
    if (score == null) return const SizedBox.shrink();

    final color = score.score >= 0.70
        ? context.colors.success
        : score.score >= 0.50
            ? context.colors.warning
            : context.colors.danger;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                    '${score.percent}%',
                    style: TextStyle(
                      color: color,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      score.levelLabel,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      score.percentLabel,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (score.breakdown.isNotEmpty)
                      Text(
                        score.breakdown,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (_occasionId != null && score.occasionScore <= 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.colors.dangerSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 18, color: context.colors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Seçtiğin etkinlik için uygun olmayan parçalar var. '
                      'Yine de kaydedebilirsin; önerilerde bu kombin '
                      'kullanılmaz.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.danger,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (score.reasons.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final reason in score.reasons.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle_outline,
                        size: 15, color: context.colors.slate),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        reason,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _improvementCard(ThemeData theme, Map<int, ClothingItem> byId) {
    if (_improveLoading && _improvement == null) {
      return _surface(
        child: const Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Expanded(child: Text('Dolabında daha iyi seçenek arıyorum…')),
          ],
        ),
      );
    }
    final imp = _improvement;
    if (imp == null || imp.isEmpty) return const SizedBox.shrink();
    return _surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_outlined,
                  size: 20, color: context.colors.slate),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Öneriler', style: theme.textTheme.titleMedium),
              ),
              if (imp.weather != null)
                Text(imp.weather!, style: theme.textTheme.bodySmall),
            ],
          ),
          for (final text in [...imp.weakPairs, ...imp.tips])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline,
                      size: 16, color: context.colors.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(text, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          if (imp.swaps.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Dolabından alternatifler',
                style: theme.textTheme.titleSmall),
            for (final alt in imp.swaps) _alternativeRow(theme, alt, 'Dene'),
          ],
          if (imp.additions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Eklemeyi düşün', style: theme.textTheme.titleSmall),
            for (final alt in imp.additions)
              _alternativeRow(theme, alt, 'Ekle'),
          ],
        ],
      ),
    );
  }

  Widget _alternativeRow(
      ThemeData theme, OutfitAlternative alt, String action) {
    final gain = (alt.gain * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          ClothingThumb(item: alt.item, width: 44, height: 54),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(alt.reason, style: theme.textTheme.bodyMedium),
                Text(
                  gain > 0
                      ? 'Uyum %${alt.percent} (+$gain)'
                      : 'Uyum %${alt.percent}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.colors.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _applyAlternative(alt),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  Widget _selectedSection(ThemeData theme, List<ClothingItem> items) {
    return _surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Seçilen parçalar (${items.length})',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (items.isNotEmpty)
                TextButton(
                  onPressed: () {
                    setState(() => _selected.clear());
                    _scheduleEvaluation();
                  },
                  child: const Text('Temizle'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Text(
              'Dolabından parça seçerek kombinini oluştur.',
              style: theme.textTheme.bodySmall,
            )
          else
            SizedBox(
              height: 108,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final item = items[i];
                  return Stack(
                    children: [
                      ClothingThumb(item: item, width: 82, height: 104),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Material(
                          color: context.colors.card,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _toggle(item),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.close, size: 14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _detailsSection(ThemeData theme, List<OccasionGroup> groups) {
    return _surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Kombin bilgileri', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            maxLength: 60,
            decoration: const InputDecoration(
              labelText: 'Kombin adı (isteğe bağlı)',
              hintText: 'Örn. Hafta sonu şehir kombini',
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _descCtrl,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Açıklama (isteğe bağlı)',
              hintText: 'Örn. Beyaz sneaker ile daha rahat',
            ),
          ),
          const SizedBox(height: 6),
          Text('Amaç / ortam (birden fazla seçebilirsin)',
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            _occasionIds.isEmpty
                ? 'Seçersen puan etkinlik uyumunu da kapsar.'
                : 'Puan ilk seçtiğin ortama göre hesaplanır.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final group in groups)
                FilterChip(
                  label: Text(group.label),
                  selected: _occasionIds.contains(group.id),
                  onSelected: (on) {
                    setState(() {
                      on
                          ? _occasionIds.add(group.id)
                          : _occasionIds.remove(group.id);
                    });
                    _scheduleEvaluation();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_reservedEventId == null
                  ? Icons.event_outlined
                  : Icons.event_available),
              title: Text(_reservedEventId == null
                  ? 'Bir etkinlik için ayır (isteğe bağlı)'
                  : '$_reservedEventTitle için ayrıldı'),
              subtitle: const Text(
                  'Ayrılan kombin önerilerde en sona alınır, giyerken uyarırım'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickReservation,
            ),
          ),
        ],
      ),
    );
  }
}

class _PickCard extends StatelessWidget {
  const _PickCard({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ClothingItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (item.colorName != null) item.colorName!,
      if (item.pattern != null &&
          item.pattern != 'duz' &&
          item.pattern != 'bilinmiyor')
        patternLabel(item.pattern),
    ].join(' · ');

    return Material(
      color: context.colors.card,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? context.colors.primary : context.colors.line,
              width: selected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClothingThumb(
                      item: item,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                    if (selected)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: context.colors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check,
                            size: 15,
                            color: context.colors.onPrimary,
                          ),
                        ),
                      ),
                    if (!item.isWearable)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: context.colors.warningSurface,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            item.isDirty ? 'Kirli' : 'Ütü gerek',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: context.colors.warning,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoryLabel(item.category),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle.isEmpty ? 'Renk bilgisi yok' : subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyWardrobe extends StatelessWidget {
  const _EmptyWardrobe({this.error, required this.onRetry});

  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.checkroom_outlined,
                size: 46, color: context.colors.slate),
            const SizedBox(height: 12),
            Text(
              error == null
                  ? 'Kombin oluşturmak için önce dolabına parça eklemelisin.'
                  : friendlyError(error),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_outlined, size: 18),
                label: const Text('Tekrar dene'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
