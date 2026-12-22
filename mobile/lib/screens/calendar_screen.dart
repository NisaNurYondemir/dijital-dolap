import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/calendar.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/occasion_group.dart';
import 'package:dijital_dolap/models/week_plan.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/providers/week_plan_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/confirm_delete_dialog.dart';
import 'package:dijital_dolap/widgets/event_outfits_sheet.dart';
import 'package:dijital_dolap/widgets/mini_calendar.dart';
import 'package:dijital_dolap/widgets/occasion_group_dialog.dart';
import 'package:dijital_dolap/widgets/planner_entry_card.dart';

/// Takvim sekmesi: yaklaşan kıyafet gerektiren olaylar + hazırlık uyarıları.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CalendarProvider>().loadAll();
      final city = context.read<WeatherProvider>().city;
      context.read<WeekPlanProvider>().load(
            latitude: city?.latitude,
            longitude: city?.longitude,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<CalendarProvider>();
    final week = context.watch<WeekPlanProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Takvim')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editEvent(context),
        icon: const Icon(Icons.event_available),
        label: const Text('Olay ekle'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final city = context.read<WeatherProvider>().city;
          await Future.wait([
            context.read<CalendarProvider>().loadAll(),
            context.read<WeekPlanProvider>().load(
                  latitude: city?.latitude,
                  longitude: city?.longitude,
                ),
          ]);
        },
        child: p.loading && p.events.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : p.error != null && p.events.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        friendlyError(p.error),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : _buildList(context, p, week),
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    CalendarProvider p,
    WeekPlanProvider week,
  ) {
    final plans = week.plansSafe;
    if (p.events.isEmpty && plans.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          MiniCalendar(eventDates: const {}, plannedDates: p.planned.days),
          const SizedBox(height: 12),
          PlannerEntryCard(planned: p.planned),
          const SizedBox(height: 48),
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Yaklaşan bir olay yok. Düğün, nişan veya özel bir\n'
                'gün için hatırlatıcı ekleyebilirsin.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: p.events.length + (plans.isNotEmpty ? 1 : 0) + 2,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        if (i == 0) {
          return MiniCalendar(
            eventDates: p.events.map((e) => _dayOf(e.eventDate)).toSet(),
            plannedDates: p.planned.days,
          );
        }
        if (i == 1) return PlannerEntryCard(planned: p.planned);
        final i2 = i - 2;
        if (plans.isNotEmpty && i2 == 0) {
          return _WeekPlanSection(result: week.data!);
        }
        final index = i2 - (plans.isNotEmpty ? 1 : 0);
        return _EventTile(
          event: p.events[index],
          onEdit: () =>
              _editEvent(context, existing: p.events[index]),
        );
      },
    );
  }

  Future<void> _editEvent(BuildContext context,
      {CalendarEvent? existing}) async {
    final ok = await showDialog<Object>(
      context: context,
      builder: (_) =>
          _EventDialog(existing: existing),
    );
    if (ok != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(existing == null
            ? 'Olay eklendi'
            : 'Olay güncellendi')),
      );
      // Yeni olay için hemen kombin önerilerini göster
      if (ok is CalendarEvent && context.mounted) {
        await showEventOutfitsSheet(context, ok);
      }
    }
  }
}

const _kinds = <String, String>{
  'dugun': 'Düğün',
  'nisan': 'Nişan',
  'kina': 'Kına',
  'nikah': 'Nikah',
  'mezuniyet': 'Mezuniyet',
  'ozel_gun': 'Özel gün',
  'sinav': 'Sınav',
  'bayram': 'Bayram',
  'dogum_gunu': 'Doğum günü',
  'haftalik_plan': 'Haftalık plan',
  'genel': 'Genel',
};

/// Kullanıcının kategori adını, hazırlık uyarılarının anladığı olay
/// türüne eşler. Eşleşme yoksa genel bir olay kabul edilir.
String _kindForOccasion(OccasionGroup? group) {
  final name = group?.name.trim().toLowerCase() ?? '';
  if (name.isEmpty) return 'genel';
  if (name.contains('düğün') || name.contains('dugun')) return 'dugun';
  if (name.contains('nişan') || name.contains('nisan')) return 'nisan';
  if (name.contains('kına') || name.contains('kina')) return 'kina';
  if (name.contains('nikah')) return 'nikah';
  if (name.contains('mezuniyet')) return 'mezuniyet';
  if (name.contains('özel gün') || name.contains('ozel gun')) {
    return 'ozel_gun';
  }
  return 'genel';
}

/// Hafta planı: yaklaşan olaylar için hava + hazır set kartı.
class _WeekPlanSection extends StatelessWidget {
  const _WeekPlanSection({required this.result});
  final WeekPlanResult result;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 2),
          child: Text(
            'Önümüzdeki hafta',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final plan in result.plans.take(4))
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: context.colors.heroGradient,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: context.colors.shadow,
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      plan.needsOuterwear
                          ? Icons.ac_unit
                          : Icons.event_outlined,
                      size: 20,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${daysLeftText(plan.daysLeft)}: ${plan.title}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          if (plan.weatherHeadline != null)
                            Text(
                              plan.weatherHeadline!,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Hazır set görselleri
                    Row(
                      children: [
                        for (final id in plan.itemIds)
                          if (result.item(id) != null)
                            Container(
                              margin: const EdgeInsets.only(left: 5),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: Colors.white.withValues(alpha: 0.9),
                              ),
                              padding: const EdgeInsets.all(2),
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: _imagePathOf(result, id) != null
                                    ? _PlanThumb(_imagePathOf(result, id)!)
                                    : PlanCategoryIcon(
                                        category: result.item(id)!.category,
                                      ),
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  plan.message,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  String? _imagePathOf(WeekPlanResult result, int id) {
    final img = result.item(id)?.imagePath;
    if (img == null || img.isEmpty) return null;
    return '${ApiClient.baseUrl}/'
        '${img.replaceAll('\\', '/').replaceFirst(RegExp('^/'), '')}';
  }
}

/// Ana kategoriye göre simge; fotoğrafı olmayan parçalar için.
IconData mainCategoryIcon(String main) {
  switch (main) {
    case 'ust':
      return Icons.checkroom;
    case 'dis':
      return Icons.dry_cleaning;
    case 'alt':
      return Icons.straighten;
    case 'tek':
      return Icons.woman;
    case 'ayakkabi':
      return Icons.directions_walk;
    case 'aksesuar':
      return Icons.watch;
    case 'ic':
      return Icons.layers;
    default:
      return Icons.help_outline;
  }
}

/// Fotoğrafsız parça: kategori simgesi, üzerine gelince alt tür adı.
class PlanCategoryIcon extends StatelessWidget {
  const PlanCategoryIcon({super.key, required this.category});
  final String category;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: categoryLabel(category),
      child: Container(
        color: context.colors.background,
        alignment: Alignment.center,
        child: Icon(
          mainCategoryIcon(mainOf(category)),
          size: 20,
          color: context.colors.slate,
          semanticLabel: categoryLabel(category),
        ),
      ),
    );
  }
}

class _PlanThumb extends StatelessWidget {
  const _PlanThumb(this.url);
  final String url;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.tile,
      child: Image.network(
        url,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => Container(
          color: context.colors.background,
          child: Icon(Icons.checkroom, size: 16, color: context.colors.slate),
        ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event, required this.onEdit});

  final CalendarEvent event;
  final VoidCallback onEdit;

  String get _daysText => daysLeftText(daysUntil(event.eventDate));

  @override
  Widget build(BuildContext context) {
    final p = context.watch<CalendarProvider>();
    final occasion = context.watch<OccasionProvider>().byId(
          event.occasionGroupId,
        );
    final typeLabel = occasion?.label ?? (_kinds[event.kind] ?? event.kind);
    final insights = p.insights
        .where((i) => i.eventId == event.id)
        .toList();
    final insight = insights.isEmpty ? null : insights.first;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: insight != null && !insight.ready
              ? context.colors.danger
              : context.colors.line.withValues(alpha: 0.7),
          width: insight != null && !insight.ready ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: context.colors.shadow,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${event.eventDate.day}',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontSize: 18),
                ),
                Text(
                  _monthName(event.eventDate.month),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(event.title,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '$_daysText · $typeLabel',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (insight != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    insight.message,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(
                          color: insight.ready
                              ? context.colors.success
                              : context.colors.danger,
                        ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.auto_awesome_outlined),
            tooltip: 'Kombin önerileri',
            onPressed: () => showEventOutfitsSheet(context, event),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Sil',
            onPressed: () async {
              if (event.id == null) return;
              final ok = await confirmDelete(
                context,
                title: 'Etkinlik silinsin mi?',
                message: '"${event.title}" takvimden kaldırılacak.',
              );
              if (ok && context.mounted) {
                context.read<CalendarProvider>().delete(event.id!);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Düzenle',
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }

  static const _months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];

  String _monthName(int month) {
    if (month < 1 || month > 12) return '';
    return _months[month - 1];
  }
}

class _EventDialog extends StatefulWidget {
  const _EventDialog({this.existing});

  final CalendarEvent? existing;

  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  late final TextEditingController _controller;
  late DateTime _date;
  int? _occasionId;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _controller = TextEditingController(text: existing?.title ?? '');
    _occasionId = existing?.occasionGroupId;
    _date = existing?.eventDate ?? DateTime.now().add(const Duration(days: 7));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final occasions = context.read<OccasionProvider>();
      if (occasions.groups.isEmpty && !occasions.loading) {
        occasions.load();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day, 18));
    }
  }

  Future<void> _createGroup() async {
    final created = await showOccasionGroupDialog(context);
    if (created != null && mounted) {
      setState(() => _occasionId = created.id);
    }
  }

  Future<void> _save() async {
    final title = _controller.text.trim();
    if (title.length < 2) return;
    final provider = context.read<CalendarProvider>();
    final group = context.read<OccasionProvider>().byId(_occasionId);
    final kind = _occasionId == null
        ? 'genel'
        : (group != null
            ? _kindForOccasion(group)
            : (widget.existing?.kind ?? 'genel'));
    final event = CalendarEvent(
      id: widget.existing?.id,
      title: title,
      kind: kind,
      eventDate: _date,
      occasionGroupId: _occasionId,
      note: widget.existing?.note,
    );
    final dynamic result;
    if (widget.existing == null) {
      result = await provider.create(event);
      if (result == null) {
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop(false);
        return;
      }
    } else {
      final ok = await provider.update(event);
      if (!ok) {
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop(false);
        return;
      }
      result = true;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final occasions = context.watch<OccasionProvider>();
    final groups = occasions.groups;
    final selectedId = groups.any((g) => g.id == _occasionId)
        ? _occasionId
        : null;

    return AlertDialog(
      title: Text(widget.existing == null ? 'Olay ekle' : 'Olayı düzenle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Özel gün adı',
                hintText: 'Örn. Ayşe’nin düğünü',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              style: Theme.of(context).textTheme.bodyLarge,
              key: ValueKey('event-occasion-$selectedId-${groups.length}'),
              initialValue: selectedId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Özel gün tipi',
              ),
              hint: const Text('Kategori seç'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Kategori seçilmedi'),
                ),
                for (final group in groups)
                  DropdownMenuItem<int?>(
                    value: group.id,
                    child: Text(
                      group.label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _occasionId = value),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: occasions.loading ? null : _createGroup,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Yeni kategori'),
              ),
            ),
            if (occasions.loading && groups.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (!occasions.loading && groups.isEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Henüz kombin kategorin yok. “Yeni kategori” ile '
                  'düğün, iş, tatil gibi bir grup oluşturabilirsin.',
                  style: TextStyle(fontSize: 12, color: context.colors.slate),
                ),
              ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(
                  '${_date.day}/${_date.month}/${_date.year}',
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(widget.existing == null ? 'Ekle' : 'Kaydet'),
        ),
      ],
    );
  }
}

/// Bugünden etkinlik gününe kaç takvim günü olduğu (saat farkı sayılmaz):
/// yarın sabah 09.00'daki etkinlik, şu an saat 22.00 olsa da 1 gün sonradır.
int daysUntil(DateTime eventDate, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(eventDate.year, eventDate.month, eventDate.day);
  return day.difference(today).inDays;
}

/// Etkinliğe kalan gün: 0 -> "Bugün", 1 -> "Yarın", -1 -> "Dün",
/// geçmiş günler "N gün önce", aksi hâlde "N gün sonra".
String daysLeftText(int days) {
  if (days == 0) return 'Bugün';
  if (days == 1) return 'Yarın';
  if (days == -1) return 'Dün';
  if (days < 0) return '${-days} gün önce';
  return '$days gün sonra';
}
