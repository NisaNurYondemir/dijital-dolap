import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/calendar.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/occasion_group.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/week_plan.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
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

  /// Takvimde dokunulan gün; null ise liste bugünden başlar.
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CalendarProvider>().loadAll();
      context.read<OutfitProvider>().loadAll();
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
        label: const Text('Etkinlik ekle'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final city = context.read<WeatherProvider>().city;
          await Future.wait([
            context.read<CalendarProvider>().loadAll(),
            context.read<OutfitProvider>().loadAll(),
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
    final today = _dayOf(DateTime.now());
    final day = _selectedDay;
    // Gün seçilmediyse bugün ve sonrası, seçildiyse (geçmiş de olsa) o gün.
    final events = [
      for (final e in p.events)
        if (day == null
            ? !_dayOf(e.eventDate).isBefore(today)
            : _dayOf(e.eventDate) == day)
          e,
    ];
    final header = [
      MiniCalendar(
        eventDates: p.events.map((e) => _dayOf(e.eventDate)).toSet(),
        plannedDates: p.planned.days,
        initialDate: day,
        onDaySelected: (d) =>
            setState(() => _selectedDay = d == day ? null : d),
      ),
      PlannerEntryCard(planned: p.planned),
      if (day != null)
        _SelectedDayBar(
          day: day,
          onClear: () => setState(() => _selectedDay = null),
        ),
      if (events.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            day != null
                ? 'Bu günde etkinlik yok.'
                : 'Yaklaşan bir etkinlik yok. Düğün, nişan veya özel bir gün '
                    'için hatırlatıcı ekleyebilirsin.',
            textAlign: TextAlign.center,
          ),
        ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: header.length + events.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        if (i < header.length) return header[i];
        final event = events[i - header.length];
        return _EventTile(
          key: ValueKey('event-${event.id}'),
          event: event,
          week: week.data,
          onEdit: () => _editEvent(context, existing: event),
        );
      },
    );
  }

  Future<void> _editEvent(BuildContext context,
      {CalendarEvent? existing}) async {
    // Kaydedildiyse olay döner; vazgeçildiyse null.
    final saved = await showDialog<CalendarEvent>(
      context: context,
      builder: (_) => _EventDialog(existing: existing),
    );
    if (saved != null && context.mounted) {
      // Kaydedilen etkinlik seçili günde değilse listede kaybolmasın.
      if (_selectedDay != null && _dayOf(saved.eventDate) != _selectedDay) {
        setState(() => _selectedDay = null);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(existing == null
            ? 'Etkinlik eklendi'
            : 'Etkinlik güncellendi')),
      );
      // Yeni olay için hemen kombin önerilerini göster
      if (existing == null) {
        await showEventOutfitsSheet(context, saved);
      }
    }
  }
}

const _months = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

String _monthName(int month) {
  if (month < 1 || month > 12) return '';
  return _months[month - 1];
}

/// Seçili günün adı ve bütün listeye dönüş düğmesi.
class _SelectedDayBar extends StatelessWidget {
  const _SelectedDayBar({required this.day, required this.onClear});

  final DateTime day;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '${day.day} ${_monthName(day.month)}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.colors.ink,
            ),
          ),
        ),
        TextButton(
          onPressed: onClear,
          child: const Text('Yaklaşanları göster'),
        ),
      ],
    );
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

/// Bir olay ve kombini tek kartta: ayrılan kombin, yoksa hava durumuna
/// göre öneri; ikisinin altında ayırma düğmeleri.
class _EventTile extends StatefulWidget {
  const _EventTile({
    super.key,
    required this.event,
    required this.week,
    required this.onEdit,
  });

  final CalendarEvent event;

  /// Önümüzdeki 7 günün hava ve kombin önerileri (yüklenmediyse null).
  final WeekPlanResult? week;
  final VoidCallback onEdit;

  @override
  State<_EventTile> createState() => _EventTileState();
}

class _EventTileState extends State<_EventTile> {
  bool _reserving = false;

  CalendarEvent get event => widget.event;

  /// Karttaki öneriyi doğrudan bu olaya ayırır.
  Future<void> _reserve(List<int> itemIds) async {
    if (_reserving) return;
    final ok = await confirmMoveReservation(
      context,
      clothingIds: itemIds,
      eventId: event.id!,
    );
    if (!ok || !mounted) return;
    setState(() => _reserving = true);
    final provider = context.read<OutfitProvider>();
    final outfit = await provider.reserveForEvent(
      itemIds,
      eventId: event.id!,
      occasionId: event.occasionGroupId,
    );
    if (!mounted) return;
    setState(() => _reserving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(outfit == null
          ? friendlyError(provider.error ?? 'Kombin ayrılamadı')
          : 'Kombin "${event.title}" için ayrıldı'),
    ));
  }

  Future<void> _delete() async {
    if (event.id == null) return;
    final ok = await confirmDelete(
      context,
      title: 'Etkinlik silinsin mi?',
      message: '"${event.title}" takvimden kaldırılacak.',
    );
    if (ok && mounted) context.read<CalendarProvider>().delete(event.id!);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<CalendarProvider>();
    final text = Theme.of(context).textTheme;
    final occasion = context.watch<OccasionProvider>().byId(
          event.occasionGroupId,
        );
    final reserved = context.watch<OutfitProvider>().reservedFor(event.id);
    final typeLabel = occasion?.label ?? (_kinds[event.kind] ?? event.kind);
    final days = daysUntil(event.eventDate);
    final plan = widget.week?.plans
        .where((plan) => plan.eventId == event.id)
        .firstOrNull;
    // Kombin ayrıldıysa "eksik" uyarısı gösterilmez.
    final warning = reserved != null
        ? null
        : p.insights
            .where((i) => i.eventId == event.id && !i.ready)
            .firstOrNull;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: warning != null
              ? context.colors.danger
              : context.colors.line.withValues(alpha: 0.7),
          width: warning != null ? 1.5 : 1,
        ),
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
            children: [
              SizedBox(
                width: 56,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${event.eventDate.day}',
                      style: text.titleMedium?.copyWith(fontSize: 18),
                    ),
                    Text(
                      _monthName(event.eventDate.month),
                      style: text.bodySmall,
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
                    Text(event.title, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      [
                        daysLeftText(days),
                        typeLabel,
                        ?plan?.weatherHeadline,
                      ].join(' · '),
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Düzenle',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onEdit,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Sil',
                visualDensity: VisualDensity.compact,
                onPressed: _delete,
              ),
            ],
          ),
          if (warning != null) ...[
            const SizedBox(height: 6),
            Text(
              warning.message,
              style: text.bodySmall?.copyWith(color: context.colors.danger),
            ),
          ],
          // Geçmiş olaya kombin ayrılamaz.
          if (event.id != null && days >= 0) ..._outfitArea(reserved, plan),
        ],
      ),
    );
  }

  List<Widget> _outfitArea(Outfit? reserved, WeekPlan? plan) {
    final suggested = [
      for (final id in plan?.itemIds ?? const <int>[]) ?widget.week?.item(id),
    ];
    final pieces = reserved != null
        ? [
            for (final c in reserved.clothes)
              (category: c.category, image: c.imageUrlFor(ApiClient.baseUrl)),
          ]
        : [
            for (final i in suggested)
              (category: i.category, image: _planImage(i)),
          ];
    void openSheet() => showEventOutfitsSheet(context, event);

    return [
      const SizedBox(height: 10),
      if (pieces.isNotEmpty) ...[
        Row(
          children: [
            Icon(
              reserved != null
                  ? Icons.event_available
                  : Icons.auto_awesome_outlined,
              size: 16,
              color: reserved != null
                  ? context.colors.success
                  : context.colors.slate,
            ),
            const SizedBox(width: 6),
            Text(
              reserved != null ? 'Ayırdığın kombin' : 'Önerilen kombin',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: reserved != null
                    ? context.colors.success
                    : context.colors.slate,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final piece in pieces)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 52,
                  height: 62,
                  child: piece.image != null
                      ? _PlanThumb(piece.image!)
                      : PlanCategoryIcon(category: piece.category),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
      if (reserved != null)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: openSheet,
            child: const Text('Değiştir veya kaldır'),
          ),
        )
      else if (suggested.isNotEmpty)
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _reserving
                    ? null
                    : () => _reserve([for (final i in suggested) i.id]),
                child: Text(_reserving ? 'Ayrılıyor…' : 'Bunu ayır'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _reserving ? null : openSheet,
                child: const Text('Diğerleri'),
              ),
            ),
          ],
        )
      else
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: openSheet,
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: const Text('Kombin seç ve ayır'),
          ),
        ),
    ];
  }

  String? _planImage(PlanItem item) {
    final img = item.imagePath;
    if (img == null || img.isEmpty) return null;
    return '${ApiClient.baseUrl}/'
        '${img.replaceAll('\\', '/').replaceFirst(RegExp('^/'), '')}';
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
  bool _saving = false;
  String? _error;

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
    // Yanıt beklenirken ikinci dokunuş olayı bir kez daha eklemesin.
    if (_saving) return;
    final title = _controller.text.trim();
    if (title.length < 2) {
      setState(() => _error = 'Etkinlik adı en az 2 harf olmalı');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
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
    final CalendarEvent? saved;
    if (widget.existing == null) {
      saved = await provider.create(event);
    } else {
      saved = await provider.update(event) ? event : null;
    }
    if (!mounted) return;
    if (saved == null) {
      // Pencere açık kalır: yazılanlar kaybolmaz, tekrar denenebilir.
      setState(() {
        _saving = false;
        _error = provider.mutationError ?? 'Etkinlik kaydedilemedi';
      });
      return;
    }
    Navigator.of(context, rootNavigator: true).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final occasions = context.watch<OccasionProvider>();
    final groups = occasions.groups;
    final selectedId = groups.any((g) => g.id == _occasionId)
        ? _occasionId
        : null;

    return AlertDialog(
      title: Text(widget.existing == null ? 'Etkinlik ekle' : 'Etkinliği düzenle'),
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
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(fontSize: 13, color: context.colors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving
              ? 'Kaydediliyor…'
              : (widget.existing == null ? 'Ekle' : 'Kaydet')),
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
