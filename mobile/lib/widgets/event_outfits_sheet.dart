import 'package:flutter/material.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/calendar.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/screens/outfit_detail_screen.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';

/// Bir olaya uygun kombinleri listeler: önce olaya ayrılmış kombin, sonra
/// o amaçla kaydedilmiş kombinler, en son öneri motorunun adayları. Her
/// kombin kendi düğmesiyle olaya ayrılabilir.
/// Kartlara fotoğraflarla gösterilir; tıklayınca kombin detay sayfası
/// (giyim geçmişi, puanlar, sıcaklık hissi) açılır.
Future<void> showEventOutfitsSheet(
  BuildContext context,
  CalendarEvent event,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _EventOutfitsSheet(event: event),
  );
}

class _EventOutfitsSheet extends StatefulWidget {
  const _EventOutfitsSheet({required this.event});

  final CalendarEvent event;

  @override
  State<_EventOutfitsSheet> createState() => _EventOutfitsSheetState();
}

class _EventOutfitsSheetState extends State<_EventOutfitsSheet> {
  List<Outfit>? _suggestions;
  bool _savedLoaded = false;
  bool _busy = false;
  String? _error;
  String? _actionError;

  /// Bugünkü ve ileri tarihli olaylara kombin ayrılabilir.
  late final bool _canReserve = () {
    final now = DateTime.now();
    final d = widget.event.eventDate;
    return widget.event.id != null &&
        !DateTime(d.year, d.month, d.day)
            .isBefore(DateTime(now.year, now.month, now.day));
  }();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final provider = context.read<OutfitProvider>();
    await provider.loadAll();
    if (!mounted) return;
    setState(() {
      _savedLoaded = true;
      _error = provider.outfitsError;
    });
    try {
      final suggestions = await OutfitRepository().getSuggestions(
        occasionId: widget.event.occasionGroupId,
      );
      if (!mounted) return;
      setState(() => _suggestions = suggestions);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  Future<void> _reserve(Outfit outfit) async {
    if (_busy) return;
    final ok = await confirmMoveReservation(
      context,
      clothingIds: [for (final c in outfit.clothes) c.id],
      eventId: widget.event.id!,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    final provider = context.read<OutfitProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final reserved = await provider.reserveForEvent(
      [for (final c in outfit.clothes) c.id],
      outfitId: outfit.id,
      eventId: widget.event.id!,
      occasionId: widget.event.occasionGroupId,
    );
    if (!mounted) return;
    if (reserved == null) {
      setState(() {
        _busy = false;
        _actionError = friendlyError(provider.error ?? 'Kombin ayrılamadı');
      });
      return;
    }
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
      content: Text('Kombin "${widget.event.title}" için ayrıldı'),
    ));
  }

  Future<void> _release(Outfit outfit) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    final provider = context.read<OutfitProvider>();
    final updated = await provider.setReservation(outfit, null);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (updated == null) {
        _actionError = friendlyError(provider.error ?? 'Ayırma kaldırılamadı');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final occasion = context.watch<OccasionProvider>().byId(
          widget.event.occasionGroupId,
        );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bu etkinlik için kombinler',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  widget.event.title,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: context.colors.slate),
                ),
                if (occasion != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Kategori: ${occasion.label} · ${occasion.typeLabel}',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(
                            color: context.colors.slate,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _body(controller)),
        ],
      ),
    );
  }

  Widget _body(ScrollController controller) {
    final all = context.watch<OutfitProvider>().outfits;
    final groupId = widget.event.occasionGroupId;
    final reserved = [
      for (final o in all)
        if (widget.event.id != null && o.reservedEvent?.id == widget.event.id)
          o,
    ];
    final saved = [
      for (final o in all)
        if (!reserved.contains(o) &&
            (groupId == null || o.groups.any((g) => g.id == groupId)))
          o,
    ];
    // Zaten kaydedilmiş kombin öneri olarak ikinci kez gösterilmez.
    final shownKeys = {for (final o in reserved.followedBy(saved)) _keyOf(o)};
    final suggestions = [
      for (final o in _suggestions ?? const <Outfit>[])
        if (!shownKeys.contains(_keyOf(o))) o,
    ];
    final empty = reserved.isEmpty && saved.isEmpty && suggestions.isEmpty;
    if (empty && _error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            friendlyError(_error),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (empty && (!_savedLoaded || _suggestions == null)) {
      return const Center(child: CircularProgressIndicator());
    }
    if (empty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Bu etkinlik için uygun kombin bulunamadı. Seçilen kategoriye '
            'uygun parça yoksa dolabına birkaç parça ekleyebilir veya '
            'kategori tipini değiştirebilirsin.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final statusItems =
        _uniqueItems([...reserved, ...saved, ...suggestions]);
    Widget tile(Outfit outfit, {bool isReserved = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _OutfitTile(
            outfit: outfit,
            reservedHere: isReserved,
            busy: _busy,
            onReserve: _canReserve ? () => _reserve(outfit) : null,
            onRelease: () => _release(outfit),
          ),
        );
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (_actionError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _actionError!,
              style: TextStyle(color: context.colors.danger),
            ),
          ),
        if (reserved.isNotEmpty) ...[
          _sectionLabel(context, 'Bu etkinliğe ayırdığın kombin'),
          for (final outfit in reserved) tile(outfit, isReserved: true),
        ],
        if (saved.isNotEmpty) ...[
          _sectionLabel(context, 'Kaydedilmiş kombinler'),
          for (final outfit in saved) tile(outfit),
        ],
        if (suggestions.isNotEmpty) ...[
          _sectionLabel(context, 'Öneriler'),
          for (final outfit in suggestions) tile(outfit),
        ],
        // Parça durumu ayrıntıdır; istenince açılır.
        ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          shape: const Border(),
          title: const Text(
            'Parçaların durumu',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          children: [_ItemStatusSection(items: statusItems)],
        ),
      ],
    );
  }

  String _keyOf(Outfit outfit) =>
      ([for (final c in outfit.clothes) c.id]..sort()).join(',');

  List<ClothingItem> _uniqueItems(List<Outfit> outfits) {
    final seen = <int>{};
    final items = <ClothingItem>[];
    for (final outfit in outfits) {
      for (final item in outfit.clothes) {
        if (seen.add(item.id)) items.add(item);
      }
    }
    items.sort((a, b) {
      final byCategory =
          categoryLabel(a.category).compareTo(categoryLabel(b.category));
      return byCategory != 0 ? byCategory : a.id.compareTo(b.id);
    });
    return items;
  }
}

Widget _sectionLabel(BuildContext context, String text) {
  return Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: context.colors.slate,
        letterSpacing: 0.4,
      ),
    ),
  );
}

/// Kombinlerdeki parçaları "müsait" ve "müsait değil" olarak ikiye ayırır.
class _ItemStatusSection extends StatelessWidget {
  const _ItemStatusSection({required this.items});

  final List<ClothingItem> items;

  @override
  Widget build(BuildContext context) {
    final ready = items.where((c) => c.isWearable).toList();
    final waiting = items.where((c) => !c.isWearable).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatusRow(
          label: 'Müsait parçalar',
          items: ready,
          color: context.colors.success,
          showReason: false,
        ),
        if (waiting.isNotEmpty) ...[
          const SizedBox(height: 10),
          _StatusRow(
            label: 'Müsait olmayan parçalar',
            items: waiting,
            color: context.colors.warning,
            showReason: true,
          ),
        ],
      ],
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.items,
    required this.color,
    required this.showReason,
  });

  final String label;
  final List<ClothingItem> items;
  final Color color;
  final bool showReason;

  String _reason(ClothingItem item) {
    final parts = <String>[
      if (item.isDirty) 'Kirli',
      if (item.needsIroning && !item.isIroned) 'Ütü bekliyor',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              showReason ? Icons.error_outline : Icons.check_circle_outline,
              size: 16,
              color: color,
            ),
            const SizedBox(width: 6),
            Text(
              '$label (${items.length})',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 22, top: 4),
            child: Text(
              'Bu grupta parça yok',
              style: TextStyle(fontSize: 12, color: context.colors.slate),
            ),
          )
        else
          SizedBox(
            height: showReason ? 150 : 126,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final item = items[i];
                return SizedBox(
                  width: 76,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClothingThumb(item: item, width: 64, height: 84),
                      const SizedBox(height: 4),
                      Text(
                        categoryLabel(item.category),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (showReason)
                        Text(
                          _reason(item),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            height: 1.15,
                            color: color,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _OutfitTile extends StatelessWidget {
  const _OutfitTile({
    required this.outfit,
    required this.reservedHere,
    required this.busy,
    required this.onReserve,
    required this.onRelease,
  });

  final Outfit outfit;

  /// Kombin bu olaya mı ayrılmış?
  final bool reservedHere;
  final bool busy;

  /// null: olay geçmişte kaldı, kombin ayrılamaz.
  final VoidCallback? onReserve;
  final VoidCallback onRelease;

  String get _availabilityText {
    final unavailable = outfit.clothes.where((c) => !c.isWearable).toList();
    if (unavailable.isEmpty) return 'Hazır';
    final dirty = unavailable.where((c) => c.isDirty).length;
    final ironing = unavailable
        .where((c) => !c.isDirty && c.needsIroning && !c.isIroned)
        .length;
    final parts = <String>[
      if (dirty > 0) '$dirty parça yıkanmalı',
      if (ironing > 0) '$ironing parça ütü bekliyor',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final ready = outfit.clothes.every((c) => c.isWearable);
    final color = ready ? context.colors.success : context.colors.warning;
    final bg = ready ? context.colors.successSurface : context.colors.warningSurface;

    return Material(
      color: context.colors.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => OutfitDetailScreen(outfit: outfit),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: ready ? context.colors.success.withValues(alpha: 0.45) : context.colors.warning.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      outfit.displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _availabilityText,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: outfit.clothes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) => ClothingThumb(
                    item: outfit.clothes[i],
                    width: 64,
                    height: 84,
                  ),
                ),
              ),
              if (outfit.reasons.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  outfit.reasons.take(2).join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.slate,
                    height: 1.35,
                  ),
                ),
              ],
              if (!reservedHere && outfit.reservedEvent != null) ...[
                const SizedBox(height: 8),
                ReservedBadge(event: outfit.reservedEvent!),
              ],
              const SizedBox(height: 10),
              if (reservedHere)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onRelease,
                    icon: const Icon(Icons.event_busy_outlined, size: 18),
                    label: const Text('Ayırmayı kaldır'),
                  ),
                )
              else if (onReserve != null)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : onReserve,
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    label: const Text('Bu etkinliğe ayır'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
