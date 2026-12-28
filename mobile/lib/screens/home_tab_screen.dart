import 'package:flutter/foundation.dart' show listEquals;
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
import 'package:dijital_dolap/models/weather.dart';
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
  const HomeTabScreen({super.key});

  @override
  State<HomeTabScreen> createState() => _HomeTabScreenState();
}

class _HomeTabScreenState extends State<HomeTabScreen> {
  DateTime _selectedDay = _dayOf(DateTime.now());
  List<Outfit>? _suggestions;
  String? _suggestionsError;

  /// Bugünün önerileri hangi şehir için istendi (devamı da onunla istenir).
  CitySuggestion? _suggestionsCity;
  List<Outfit>? _tomorrow;
  String? _tomorrowError;

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Önerilerin en son istendiği şehir; değişirse yeniden istenir.
  CitySuggestion? _requestedCity;
  int _request = 0;
  late final WeatherProvider _weather = context.read<WeatherProvider>();

  @override
  void initState() {
    super.initState();
    AppRefresh.suggestions.addListener(_loadSuggestions);
    _weather.addListener(_onWeather);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CalendarProvider>().loadAll();
      context.read<ClothingProvider>().loadAll();
      context.read<WearProvider>().load();
      context.read<OutfitProvider>().loadAll();
      _loadSuggestions();
    });
  }

  /// Kombinler sekmesinde şehir seçilince ya da kaldırılınca.
  void _onWeather() {
    if (!identical(_weather.city, _requestedCity)) _loadSuggestions();
  }

  /// [day] gününün etkinliğine ayrılmış (haftalık plan dahil) kombinler.
  /// Bugün giyilmiş olanlar yeniden gösterilmez.
  List<Outfit> _reservedOn(
      DateTime day, List<Outfit> outfits, List<WearEntry> wears) {
    final worn = {
      for (final w in wears)
        if (w.wornAt != null && _dayOf(w.wornAt!.toLocal()) == day)
          // Giyerken eklenen atkı gibi parçalar kombini başka kombin yapmaz.
          _idsOf([for (final c in w.clothes) if (!w.isExtra(c.id)) c]),
    };
    return [
      for (final o in outfits)
        if (o.reservedEvent != null &&
            _dayOf(o.reservedEvent!.eventDate.toLocal()) == day &&
            !worn.contains(_idsOf(o.clothes)))
          o,
    ];
  }

  @override
  void dispose() {
    AppRefresh.suggestions.removeListener(_loadSuggestions);
    _weather.removeListener(_onWeather);
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    if (!mounted) return;
    _requestedCity = _weather.city;
    final request = ++_request;
    await Future.wait([_loadDay(0, request), _loadDay(1, request)]);
  }

  /// day 0: bugün (anlık hava), 1: yarın (günlük tahmin).
  Future<void> _loadDay(int day, int request) async {
    final city = _requestedCity;
    try {
      final res = await OutfitRepository().getSuggestions(
        latitude: city?.latitude,
        longitude: city?.longitude,
        city: city?.name,
        day: day,
      );
      // Bu sırada yeniden istendiyse eski yanıt yenisinin üstüne yazılmaz.
      if (!mounted || request != _request) return;
      setState(() {
        if (day == 0) {
          _suggestions = res;
          _suggestionsCity = city;
          _suggestionsError = null;
        } else {
          _tomorrow = res;
          _tomorrowError = null;
        }
      });
    } catch (e) {
      if (!mounted || request != _request) return;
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

  /// Bugünün listesine sıradaki önerileri ekler; yeni öneri yoksa false.
  Future<bool> _loadMoreToday() async {
    final list = _suggestions;
    // Sunucu en çok 100 öneri ileri gider.
    if (list == null || list.length > 100) return false;
    final city = _suggestionsCity;
    final more = await OutfitRepository().getSuggestions(
      latitude: city?.latitude,
      longitude: city?.longitude,
      city: city?.name,
      offset: list.length,
    );
    // Bu sırada liste baştan yüklendiyse eski sayfanın devamı eklenmez.
    if (!mounted || !identical(list, _suggestions) || more.isEmpty) {
      return false;
    }
    setState(() => list.addAll(more));
    return true;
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
    final outfits = context.watch<OutfitProvider>().outfits;
    final today = _dayOf(DateTime.now());
    final emptyText = _emptyText(clothing.items);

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
          context.read<OutfitProvider>().loadAll(),
          _loadSuggestions(),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            // ── Bugünün kombini ──
            _DayOutfitCard(
              title: 'Bugünün kombini',
              reserved: _reservedOn(today, outfits, wear.entries),
              suggestions: _suggestions,
              error: _suggestionsError,
              emptyText: emptyText,
              onMore: _loadMoreToday,
              onWorn: _loadSuggestions,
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
              reserved: _reservedOn(
                DateTime(today.year, today.month, today.day + 1),
                outfits,
                const [],
              ),
              suggestions: _tomorrow,
              error: _tomorrowError,
              emptyText: emptyText,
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

/// Parça id'lerinden sırasız anahtar.
String _idsOf(List<ClothingItem> clothes) =>
    ([for (final c in clothes) c.id]..sort()).join(',');

/// Öneri çıkmadığında neyin eksik olduğunu söyler.
String _emptyText(List<ClothingItem> items) {
  if (items.isEmpty) {
    return 'Henüz öneri yok. Dolabına parça ekledikçe öneriler burada görünür.';
  }
  final wearable = items.where((i) => i.isWearable).toList();
  final mains = {for (final i in wearable) i.effectiveMainCategory};
  final hasTop = mains.contains('ust');
  final hasBottom = mains.contains('alt');
  if (!hasTop && !hasBottom) {
    return 'Öneri için dolabında temiz bir üst ile alt giyim ya da elbise gerekiyor.';
  }
  if (!hasBottom) return 'Öneri için dolabında temiz bir alt giyim gerekiyor.';
  if (!hasTop) return 'Öneri için dolabında temiz bir üst giyim gerekiyor.';
  return 'Bugünün havasına ve tercihlerine uyan kombin çıkmadı.';
}

/// Bir günün kombini: o güne ayrılan varsa önce o, sonra öneriler. [hero] ana sayfanın başındaki büyük karttır:
/// "Giydim" ile kaydedilir, "Başka öner" sıradaki öneriyi getirir.
class _DayOutfitCard extends StatefulWidget {
  const _DayOutfitCard({
    required this.title,
    required this.suggestions,
    required this.error,
    required this.emptyText,
    this.reserved = const [],
    this.onMore,
    this.onWorn,
    this.hero = false,
  });

  final String title;
  final List<Outfit>? suggestions;
  final String? error;
  final String emptyText;

  /// O güne ayrılmış kombinler, önerilerden önce gösterilir.
  final List<Outfit> reserved;

  /// "Giydim" kaydedilince: giyilen parçalar kirliye düşmüş olabilir.
  final VoidCallback? onWorn;

  /// Eldeki öneriler bitince listeye yenilerini ekler; kalmadıysa false.
  final Future<bool> Function()? onMore;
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
    if (!identical(old.suggestions, widget.suggestions) ||
        !listEquals([for (final o in old.reserved) o.id],
            [for (final o in widget.reserved) o.id])) {
      _index = 0;
    }
  }

  /// Ayrılan kombinler ve onların aynısı olmayan öneriler.
  List<Outfit> get _shown {
    final reserved = {for (final o in widget.reserved) _idsOf(o.clothes)};
    return [
      ...widget.reserved,
      for (final o in widget.suggestions ?? const <Outfit>[])
        if (!reserved.contains(_idsOf(o.clothes))) o,
    ];
  }

  Future<void> _next() async {
    if (_busy) return;
    final list = widget.suggestions;
    if (_index + 1 < _shown.length) {
      setState(() => _index++);
      return;
    }
    setState(() => _busy = true);
    String? message;
    var added = false;
    try {
      added = await widget.onMore?.call() ?? false;
      if (!added) message = 'Başka öneri kalmadı, baştan gösteriyorum.';
    } catch (e) {
      message = friendlyError(e is ApiException ? e.message : '$e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      // Liste bu sırada yenilendiyse zaten en iyi öneriden başlandı.
      if (!identical(list, widget.suggestions)) {
        message = null;
      } else if (added && _index + 1 < _shown.length) {
        _index++;
      } else {
        _index = 0;
      }
    });
    if (message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message!)));
    }
  }

  Future<void> _wear(Outfit outfit) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final entry = await wearOutfit(context, outfit);
      if (entry != null) widget.onWorn?.call();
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
    final list = _shown;
    if (widget.error != null && list.isEmpty) {
      return _message(context, Text(friendlyError(widget.error), style: note));
    }
    if (widget.suggestions == null && list.isEmpty) {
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
        Text(widget.emptyText, style: note),
      );
    }
    final outfit = list[_index < list.length ? _index : 0];
    final summary = [
      if (outfit.scorePercent != null) '%${outfit.scorePercent} uyum',
      ?OutfitHeadline.firstReason(outfit),
    ].join(' · ');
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
            ReservedOverlay(
              event: outfit.reservedEvent,
              child: OutfitBoard(
                items: outfit.clothes,
                height: widget.hero ? 272 : 210,
              ),
            ),
            const SizedBox(height: 12),
            _title(context),
            const SizedBox(height: 2),
            if (summary.isNotEmpty)
              Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: context.colors.slate,
                ),
              ),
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
