import 'package:flutter/material.dart';
import 'package:dijital_dolap/screens/packing_screen.dart';
import 'package:dijital_dolap/data/app_refresh.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/screens/laundry_screen.dart';
import 'package:dijital_dolap/screens/new_outfit_screen.dart';
import 'package:dijital_dolap/screens/outfit_detail_screen.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/planner_entry_card.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/event_outfits_sheet.dart';
import 'package:dijital_dolap/widgets/outfit_board.dart';
import 'package:dijital_dolap/widgets/outfit_headline.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';
import 'package:dijital_dolap/widgets/wear_action.dart';
import 'package:dijital_dolap/widgets/week_strip.dart';

/// Ana Sayfa: bugünün kombini, hafta şeridi, yarının önerisi, son giyilen
/// kombin ve kirli kıyafet özeti.
class HomeTabScreen extends StatefulWidget {
  const HomeTabScreen({super.key, required this.onOpenSuggestions});

  /// "Daha fazla öneri gör" → Kombinler sekmesine geçiş.
  final VoidCallback onOpenSuggestions;

  @override
  State<HomeTabScreen> createState() => _HomeTabScreenState();
}

class _HomeTabScreenState extends State<HomeTabScreen> {
  DateTime _selectedDay = _dayOf(DateTime.now());
  List<Outfit>? _suggestions;
  String? _suggestionsError;
  List<Outfit>? _tomorrow;
  String? _tomorrowError;

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    AppRefresh.suggestions.addListener(_loadSuggestions);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CalendarProvider>().loadAll();
      context.read<ClothingProvider>().loadAll();
      context.read<WearProvider>().load();
      _loadSuggestions();
    });
  }

  @override
  void dispose() {
    AppRefresh.suggestions.removeListener(_loadSuggestions);
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    if (!mounted) return;
    await Future.wait([_loadDay(0), _loadDay(1)]);
  }

  /// day 0: bugün (anlık hava), 1: yarın (günlük tahmin).
  Future<void> _loadDay(int day) async {
    final city = context.read<WeatherProvider>().city;
    try {
      final res = await OutfitRepository().getSuggestions(
        latitude: city?.latitude,
        longitude: city?.longitude,
        city: city?.name,
        day: day,
      );
      if (!mounted) return;
      setState(() {
        if (day == 0) {
          _suggestions = res;
          _suggestionsError = null;
        } else {
          _tomorrow = res;
          _tomorrowError = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : 'Bağlantı hatası: $e';
      setState(() {
        if (day == 0) {
          _suggestionsError = msg;
        } else {
          _tomorrowError = msg;
        }
      });
    }
  }

  Future<void> _openNewOutfit() async {
    final created = await Navigator.of(context).push<Outfit>(
      MaterialPageRoute(builder: (_) => const NewOutfitScreen()),
    );
    if (!mounted || created == null) return;
    await context.read<OutfitProvider>().loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kombin kaydedildi!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<CalendarProvider>();
    final clothing = context.watch<ClothingProvider>();
    final wear = context.watch<WearProvider>();

    final total = clothing.items.length;
    final dirtyItems =
        clothing.items.where((i) => i.isDirty).toList();

    final selectedDayEvents = calendar.events
        .where((e) => _dayOf(e.eventDate) == _selectedDay)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Ana Sayfa')),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          context.read<CalendarProvider>().loadAll(),
          context.read<ClothingProvider>().loadAll(),
          context.read<WearProvider>().load(),
          _loadSuggestions(),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            // ── Bugünün kombini ──
            _DayOutfitCard(
              title: 'Bugünün kombini',
              suggestions: _suggestions,
              error: _suggestionsError,
              onMore: widget.onOpenSuggestions,
              hero: true,
            ),
            const SizedBox(height: 12),
            WeekStrip(
              eventDates: calendar.events
                  .map((e) => _dayOf(e.eventDate))
                  .toSet(),
              plannedDates: calendar.planned.days,
              selected: _selectedDay,
              onDaySelected: (d) => setState(() => _selectedDay = d),
            ),
            const SizedBox(height: 10),
            PlannerEntryCard(planned: calendar.planned, compact: true),
            if (selectedDayEvents.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final e in selectedDayEvents)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: e.id == null
                        ? null
                        : () => showEventOutfitsSheet(context, e),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: context.colors.card,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.colors.accent),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.event_outlined,
                              size: 16, color: context.colors.accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: context.colors.ink,
                              ),
                            ),
                          ),
                          Text(
                            'kombinler',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.slate,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.chevron_right,
                              size: 16, color: context.colors.slate),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 20),

            // ── Yarının önerisi (yarının hava tahminine göre) ──
            _DayOutfitCard(
              title: 'Yarın için öneri',
              suggestions: _tomorrow,
              error: _tomorrowError,
            ),
            const SizedBox(height: 20),

            // ── Son giyilen kombin ──
            const _SectionHeader(title: 'Son giyilen kombin'),
            const SizedBox(height: 8),
            _LastWornCard(entries: wear.entries),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openNewOutfit,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Kendi kombinini oluştur'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PackingScreen()),
                ),
                icon: const Icon(Icons.luggage_outlined, size: 18),
                label: const Text('Valiz hazırla'),
              ),
            ),
            const SizedBox(height: 20),

            // ── Kirli kıyafet durumu ──
            _SectionHeader(
              title: 'Kirli kıyafet durumu',
              actionLabel: 'Çamaşır',
              onAction: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LaundryScreen()),
              ),
            ),
            const SizedBox(height: 8),
            _DirtySummary(
              dirtyCount: dirtyItems.length,
              total: total,
              dirtyItems: dirtyItems,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontFamily: AppFonts.heading,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: context.colors.ink,
            ),
          ),
        ),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            child: Text(actionLabel!),
          ),
      ],
    );
  }
}

// ── Günün kombini ────────────────────────────────────────────────────────────

/// Bir günün en iyi önerisi. [hero] ana sayfanın başındaki büyük karttır:
/// "Giydim" ile kaydedilir, "Başka öner" sıradaki öneriyi getirir.
class _DayOutfitCard extends StatefulWidget {
  const _DayOutfitCard({
    required this.title,
    required this.suggestions,
    required this.error,
    this.onMore,
    this.hero = false,
  });

  final String title;
  final List<Outfit>? suggestions;
  final String? error;

  /// Öneriler bitince Kombinler sekmesini açar.
  final VoidCallback? onMore;
  final bool hero;

  @override
  State<_DayOutfitCard> createState() => _DayOutfitCardState();
}

class _DayOutfitCardState extends State<_DayOutfitCard> {
  int _index = 0;
  bool _busy = false;

  @override
  void didUpdateWidget(_DayOutfitCard old) {
    super.didUpdateWidget(old);
    // Liste yenilendiyse en iyi öneriden başlanır.
    if (!identical(old.suggestions, widget.suggestions)) _index = 0;
  }

  void _next() {
    final count = widget.suggestions?.length ?? 0;
    if (_index + 1 < count) {
      setState(() => _index++);
    } else {
      setState(() => _index = 0);
      widget.onMore?.call();
    }
  }

  Future<void> _wear(Outfit outfit) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await wearOutfit(context, outfit);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _title(BuildContext context) => Text(
    widget.title,
    style: TextStyle(
      fontFamily: AppFonts.heading,
      fontSize: widget.hero ? 20 : 18,
      fontWeight: FontWeight.w700,
      color: context.colors.ink,
    ),
  );

  Widget _message(BuildContext context, Widget child) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_title(context), const SizedBox(height: 10), child],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final note = TextStyle(color: context.colors.slate, fontSize: 13);
    if (widget.error != null) {
      return _message(context, Text(friendlyError(widget.error), style: note));
    }
    final list = widget.suggestions;
    if (list == null) {
      return _message(
        context,
        SizedBox(
          height: widget.hero ? 230 : 80,
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (list.isEmpty) {
      return _message(
        context,
        Text(
          'Henüz öneri yok. Dolabına parça ekledikçe öneriler burada görünür.',
          style: note,
        ),
      );
    }
    final outfit = list[_index < list.length ? _index : 0];
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OutfitDetailScreen(outfit: outfit),
        ),
      ),
      child: _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutfitBoard(
              items: outfit.clothes,
              height: widget.hero ? 272 : 210,
            ),
            const SizedBox(height: 12),
            _title(context),
            const SizedBox(height: 2),
            Text(
              [
                if (outfit.scorePercent != null)
                  '%${outfit.scorePercent} uyum',
                ?OutfitHeadline.firstReason(outfit),
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: context.colors.slate,
              ),
            ),
            if (outfit.reservedEvent != null) ...[
              const SizedBox(height: 8),
              ReservedBadge(event: outfit.reservedEvent!),
            ],
            const SizedBox(height: 8),
            _ReadyRow(ready: outfit.clothes.every((c) => c.isWearable)),
            if (widget.hero) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : () => _wear(outfit),
                      child: const Text('Giydim'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : _next,
                      child: const Text('Başka öner'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReadyRow extends StatelessWidget {
  const _ReadyRow({required this.ready});

  final bool ready;

  @override
  Widget build(BuildContext context) {
    final color = ready ? context.colors.success : context.colors.warning;
    return Row(
      children: [
        Icon(
          ready ? Icons.check_circle : Icons.error_outline,
          size: 15,
          color: color,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            ready ? 'Hepsi hazır' : 'Bazı parçalar hazırlanmalı',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Son giyilen kombin ───────────────────────────────────────────────────────

class _LastWornCard extends StatelessWidget {
  const _LastWornCard({required this.entries});

  final List<WearEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return _Card(
        child: Text(
          'Henüz giyim kaydı yok. Önerilerden "Giydim" ile kaydet.',
          style: TextStyle(color: context.colors.slate, fontSize: 13),
        ),
      );
    }
    final last = entries.first;
    final DateTime? wornAt = last.wornAt;
    String wornText;
    if (wornAt == null) {
      wornText = 'kaydedildi';
    } else {
      // Saat farkına değil takvim gününe bakılır: dün 23.00'te giyilen
      // kombin bu sabah "dün giyildi" görünür.
      final now = DateTime.now();
      final local = wornAt.toLocal();
      final days = DateTime(now.year, now.month, now.day)
          .difference(DateTime(local.year, local.month, local.day))
          .inDays;
      if (days <= 0) {
        wornText = 'bugün giyildi';
      } else if (days == 1) {
        wornText = 'dün giyildi';
      } else {
        wornText = '$days gün önce giyildi';
      }
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (last.clothes.isNotEmpty)
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: last.clothes.take(6).length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ClothingThumb(
                  item: last.clothes[i],
                  width: 76,
                  height: 96,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  wornText,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.colors.slate,
                  ),
                ),
              ),
              if (last.hasRating) ...[
                Icon(Icons.star_rounded,
                    size: 17, color: context.colors.accent),
                Text(
                  '${last.rating}/5',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.colors.ink,
                  ),
                ),
              ],
            ],
          ),
          if (last.occasion?.isNotEmpty == true) ...[
            const SizedBox(height: 3),
            Text(
              last.occasion!,
              style: TextStyle(
                fontSize: 11.5,
                color: context.colors.slate,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Kirli kıyafet özeti ──────────────────────────────────────────────────────

class _DirtySummary extends StatelessWidget {
  const _DirtySummary({
    required this.dirtyCount,
    required this.total,
    required this.dirtyItems,
  });

  final int dirtyCount;
  final int total;
  final List<ClothingItem> dirtyItems;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: dirtyCount == 0
          ? Text(
              'Kirli kıyafet yok. Dolabın hazır!',
              style: TextStyle(color: context.colors.slate, fontSize: 13),
            )
          : ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: false,
              shape: const Border(),
              title: Text(
                '$dirtyCount/$total kıyafet kirli',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: context.colors.ink,
                ),
              ),
              subtitle: const Text(
                'Detay için dokun',
                style: TextStyle(fontSize: 12),
              ),
              children: [
                for (final item in dirtyItems.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.local_laundry_service_outlined,
                            size: 16, color: context.colors.warning),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${categoryLabel(item.category)}'
                            '${item.colorName != null ? ' · ${item.colorName}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          '${item.wearCountSinceWash} giyilme',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.colors.slate,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (dirtyItems.length > 8)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+${dirtyItems.length - 8} parça daha…',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.slate,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      child: child,
    );
  }
}
