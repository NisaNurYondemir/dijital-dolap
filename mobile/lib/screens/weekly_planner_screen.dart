import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:dijital_dolap/data/planner_repository.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/occasion_group.dart';
import 'package:dijital_dolap/models/weekly_plan.dart';
import 'package:dijital_dolap/providers/calendar_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/sparkle.dart';
import 'package:dijital_dolap/widgets/thinking_bear.dart';

const _monthsTr = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
const _weekdaysTr = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String _dayLabel(DateTime d) => '${d.day} ${_monthsTr[d.month - 1]}';

enum _Stage { loading, reserved, setup, planning, result }

/// "Bu hafta ne giysem?": etkinlikleri gir, 7 günlük kişisel plan al,
/// beğenmediğin günün alternatiflerine bak, haftayı ayır.
class WeeklyPlannerScreen extends StatefulWidget {
  const WeeklyPlannerScreen({super.key, this.repository});

  /// Testlerde sahte depo verilebilir.
  final PlannerRepository? repository;

  @override
  State<WeeklyPlannerScreen> createState() => _WeeklyPlannerScreenState();
}

class _WeeklyPlannerScreenState extends State<WeeklyPlannerScreen> {
  late final PlannerRepository _repo = widget.repository ?? PlannerRepository();

  _Stage _stage = _Stage.loading;
  bool _nextWeek = false;
  DateTime _start = _today();
  List<PlanDayInput> _days = [];
  WeekState? _state;
  WeeklyPlan? _plan;
  bool _busy = false;
  bool _replanning = false;
  String? _error;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static DateTime _nextMonday() {
    final t = _today();
    return t.add(Duration(days: 8 - t.weekday));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final occasions = context.read<OccasionProvider>();
      if (occasions.groups.isEmpty) occasions.load();
      _loadWeek();
    });
  }

  Future<void> _loadWeek() async {
    setState(() {
      _stage = _Stage.loading;
      _error = null;
      _start = _nextWeek ? _nextMonday() : _today();
    });
    try {
      final state = await _repo.getWeek(_start);
      if (!mounted) return;
      _state = state;
      _days = [
        for (final d in state.days)
          PlanDayInput(
            date: d.date,
            weekday: d.weekday,
            events: List.of(d.events),
            singleOutfit: d.singleOutfit,
          ),
      ];
      setState(() => _stage = state.reserved ? _Stage.reserved : _Stage.setup);
    } catch (e) {
      if (!mounted) return;
      _days = [
        for (var i = 0; i < 7; i++)
          PlanDayInput(
            date: _start.add(Duration(days: i)),
            weekday: _weekdaysTr[_start.add(Duration(days: i)).weekday - 1],
          ),
      ];
      setState(() {
        _stage = _Stage.setup;
        _error = friendlyError(e.toString());
      });
    }
  }

  Future<void> _makePlan() async {
    final city = context.read<WeatherProvider>().city;
    setState(() {
      _stage = _Stage.planning;
      _error = null;
    });
    try {
      final plan = await _repo.plan(
        _start,
        _days,
        latitude: city?.latitude,
        longitude: city?.longitude,
      );
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _stage = _Stage.result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.setup;
        _error = friendlyError(e.toString());
      });
    }
  }

  Future<void> _reserve() async {
    final plan = _plan;
    if (plan == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _repo.reserve(plan);
      if (!mounted) return;
      context.read<CalendarProvider>().loadAll();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Haftan ayrıldı ✨ Takvimde parıldıyor')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e.toString()))));
    }
  }

  Future<void> _cancelReservation() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Plan kaldırılsın mı?'),
        content: const Text(
          'Bu haftaya ayrılan kombinler ve plan etkinlikleri silinir. '
          'Takvimdeki kendi etkinliklerin kalır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _repo.cancel(_start);
      if (!mounted) return;
      context.read<CalendarProvider>().loadAll();
      await _loadWeek();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e.toString()))));
    }
  }

  // ------------------------------------------------------------------
  // Görünüm
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bu hafta ne giysem?'),
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle
            ?.copyWith(fontSize: 22),
      ),
      body: switch (_stage) {
        _Stage.loading => const Center(child: CircularProgressIndicator()),
        _Stage.planning => const _PlanningView(),
        _Stage.reserved => _reservedView(),
        _Stage.setup => _setupView(),
        _Stage.result => _resultView(),
      },
      bottomNavigationBar: switch (_stage) {
        _Stage.setup => _bottomButton(
          icon: Icons.auto_awesome,
          label: 'Haftamı planla',
          onPressed: _makePlan,
        ),
        _Stage.result => _bottomButton(
          icon: Icons.bookmark_added_outlined,
          label: _busy ? 'Ayrılıyor…' : 'Haftayı ayır',
          onPressed: _busy || _replanning || !_hasOutfit ? null : _reserve,
        ),
        _ => null,
      },
    );
  }

  /// Ayrılacak en az bir kombin var mı?
  bool get _hasOutfit =>
      _plan?.days.any((d) => d.slots.any((s) => s.chosen != null)) ?? false;

  Widget _bottomButton({
    required IconData icon,
    required String label,
    VoidCallback? onPressed,
  }) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
  }

  Widget _weekToggle() {
    return SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: false, label: Text('Bugünden itibaren')),
        ButtonSegment(value: true, label: Text('Gelecek hafta')),
      ],
      selected: {_nextWeek},
      showSelectedIcon: false,
      onSelectionChanged: (s) {
        _nextWeek = s.first;
        _loadWeek();
      },
    );
  }

  // ---- 1) Etkinlikleri gir --------------------------------------------

  Widget _setupView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _weekToggle(),
        const SizedBox(height: 12),
        Text(
          'Hangi gün nereye gidiyorsun? Etkinliği olmayan günlere günlük '
          'kombin öneririm. Bir günde birden fazla etkinlik varsa tek kombin '
          'mi yoksa ayrı kombinler mi istediğini seç.',
          style: TextStyle(color: context.colors.slate, height: 1.35),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: context.colors.danger)),
        ],
        const SizedBox(height: 12),
        for (final day in _days)
          _DayInputCard(day: day, onChanged: () => setState(() {})),
      ],
    );
  }

  // ---- 2) Plan ---------------------------------------------------------

  Widget _resultView() {
    final plan = _plan!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _PlanHeader(
          label: plan.label,
          subtitle: plan.hasForecast
              ? 'Haftanın hava tahminine ve senin tarzına göre hazırlandı'
              : 'Senin tarzına göre hazırlandı (şehir seçersen hava da hesaba katılır)',
        ),
        const SizedBox(height: 12),
        _ShortageCard(plan: plan),
        if (_replanning)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        for (final day in plan.days)
          _DayPlanCard(
            day: day,
            items: plan.items,
            busy: _replanning,
            onShowAlternatives: (slot) => _showAlternatives(slot, plan),
          ),
        if (plan.bonus != null)
          _BonusCard(
            bonus: plan.bonus!,
            items: plan.items,
            onAdd: () => _applyBonus(plan),
          ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () => setState(() => _stage = _Stage.setup),
          icon: const Icon(Icons.edit_calendar_outlined),
          label: const Text('Etkinlikleri düzenle'),
        ),
      ],
    );
  }

  void _applyBonus(WeeklyPlan plan) {
    final bonus = plan.bonus!;
    final slot = plan.slot(bonus.slotKey);
    if (slot == null) return;
    setState(() => slot.choose(bonus.option));
    _replanAfterChoice(changedText: '${bonus.slotTitle} kombini güncellendi');
  }

  /// Bir yuvada seçim değişince: seçimler korunur, seçilen parça başka
  /// bir günde kirli kalacaksa o günler yeniden planlanır.
  Future<void> _replanAfterChoice({String? changedText}) async {
    final plan = _plan;
    if (plan == null) return;
    final city = context.read<WeatherProvider>().city;
    setState(() => _replanning = true);
    try {
      final fresh = await _repo.plan(
        _start,
        _days,
        latitude: city?.latitude,
        longitude: city?.longitude,
        locked: plan.lockedJson(),
      );
      if (!mounted) return;
      final merged = plan.replannedWith(fresh);
      final changed = merged.updatedLabels();
      setState(() {
        _plan = merged;
        _replanning = false;
      });
      final parts = [
        ?changedText,
        if (changed.isNotEmpty)
          'Kirli kalacak parça yüzünden güncellendi: ${changed.join(', ')}',
      ];
      if (parts.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parts.join('\n'))));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _replanning = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e.toString()))));
    }
  }

  Future<void> _showAlternatives(PlanSlot slot, WeeklyPlan plan) async {
    final picked = await showModalBottomSheet<PlanOption>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(
              '${slot.title} için alternatifler',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Beğendiğine dokun, plana o girsin.',
              style: TextStyle(color: context.colors.slate),
            ),
            const SizedBox(height: 12),
            if (slot.alternatives.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu gün için başka uygun kombin bulamadım.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final option in slot.alternatives)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(ctx, option),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _OptionView(option: option, items: plan.items),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => slot.choose(picked));
      await _replanAfterChoice();
    }
  }

  // ---- Ayrılmış hafta --------------------------------------------------

  Widget _reservedView() {
    final state = _state!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _weekToggle(),
        const SizedBox(height: 12),
        _PlanHeader(
          label: state.label,
          subtitle: 'Bu hafta planlandı ve kombinlerin ayrıldı',
        ),
        const SizedBox(height: 12),
        for (final day in state.days)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${day.weekday} · ${_dayLabel(day.date)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (day.reserved.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Bu gün için ayrılmış kombin yok',
                        style: TextStyle(color: context.colors.slate),
                      ),
                    ),
                  for (final r in day.reserved) ...[
                    const SizedBox(height: 8),
                    Text(
                      r.title,
                      style: TextStyle(color: context.colors.slate),
                    ),
                    const SizedBox(height: 6),
                    _ThumbRow(ids: r.itemIds, items: state.items),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => setState(() => _stage = _Stage.setup),
          icon: const Icon(Icons.refresh),
          label: const Text('Yeniden planla'),
        ),
        TextButton.icon(
          onPressed: _cancelReservation,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Planı kaldır'),
        ),
      ],
    );
  }
}

// ======================================================================
// Parçalar
// ======================================================================

class _PlanningView extends StatelessWidget {
  const _PlanningView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ThinkingBear(size: 160),
          SizedBox(height: 16),
          Text(
            'Haftanı planlıyorum…',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          SizedBox(height: 4),
          Text('Hava, etkinlikler ve tarzın hesaba katılıyor'),
        ],
      ),
    );
  }
}

class _PlanHeader extends StatelessWidget {
  const _PlanHeader({required this.label, required this.subtitle});

  final String label;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Sparkle(
      count: 6,
      seed: 7,
      maxSize: 10,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          gradient: context.colors.planGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: context.colors.planGlow, blurRadius: 16),
          ],
        ),
        child: Row(
          children: [
            Icon(Icons.auto_awesome, color: context.colors.onPlan, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                      color: context.colors.onPlan,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: context.colors.onPlan, height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dolap haftaya yetmediğinde planın başında çıkan uyarı.
class _ShortageCard extends StatelessWidget {
  const _ShortageCard({required this.plan});

  final WeeklyPlan plan;

  @override
  Widget build(BuildContext context) {
    final s = plan.shortages();
    final lines = [
      if (s.missing.isNotEmpty)
        '${s.missing.join(', ')}: giyilebilecek kombin çıkmadı.',
      if (s.laundry.isNotEmpty)
        '${s.laundry.join(', ')}: önce çamaşır yıkaman gerekiyor.',
      if (s.repeated.isNotEmpty)
        '${s.repeated.join(', ')}: haftadaki bir kombin tekrar ediyor.',
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    final style = TextStyle(color: context.colors.ink, height: 1.35);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.warningSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.warning),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: context.colors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kıyafetlerin bu haftaya yetmiyor',
                  style: style.copyWith(fontWeight: FontWeight.w800),
                ),
                for (final line in lines) ...[
                  const SizedBox(height: 4),
                  Text(line, style: style),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bir günün etkinlik girişi.
class _DayInputCard extends StatelessWidget {
  const _DayInputCard({required this.day, required this.onChanged});

  final PlanDayInput day;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${day.weekday} · ${_dayLabel(day.date)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _addEvent(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Etkinlik'),
                ),
              ],
            ),
            if (day.events.isEmpty)
              Text(
                'Günlük kombin',
                style: TextStyle(color: context.colors.slate),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in day.events)
                    InputChip(
                      label: Text(e.title),
                      onDeleted: () {
                        day.events.remove(e);
                        onChanged();
                      },
                    ),
                ],
              ),
            if (day.events.length > 1)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: day.singleOutfit,
                onChanged: (v) {
                  day.singleOutfit = v;
                  onChanged();
                },
                title: const Text('Tek kombin'),
                subtitle: Text(
                  day.singleOutfit
                      ? 'Tüm etkinliklere uyan tek bir kombin'
                      : 'Her etkinlik için ayrı kombin',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _addEvent(BuildContext context) async {
    final groups = context.read<OccasionProvider>().groups;
    final picked = await showModalBottomSheet<PlanEventInput>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _EventPickerSheet(groups: groups),
    );
    if (picked != null) {
      if (day.events.length >= 4) return;
      day.events.add(picked);
      onChanged();
    }
  }
}

class _EventPickerSheet extends StatefulWidget {
  const _EventPickerSheet({required this.groups});
  final List<OccasionGroup> groups;

  @override
  State<_EventPickerSheet> createState() => _EventPickerSheetState();
}

class _EventPickerSheetState extends State<_EventPickerSheet> {
  final _title = TextEditingController();
  String _type = 'casual';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Etkinlik seç', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in widget.groups)
                ActionChip(
                  avatar: g.emoji != null && g.emoji!.trim().isNotEmpty
                      ? Text(g.emoji!)
                      : null,
                  label: Text(g.name),
                  onPressed: () => Navigator.pop(
                    context,
                    PlanEventInput(
                      title: g.name,
                      occasionGroupId: g.id,
                      occasionType: g.occasionType,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Ya da kendin yaz',
            style: TextStyle(color: context.colors.slate),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _title,
            maxLength: 60,
            decoration: const InputDecoration(
              hintText: 'ör. Doğum günü yemeği',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            style: Theme.of(context).textTheme.bodyLarge,
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Etkinlik tipi'),
            items: [
              for (final e in occasionTypeLabels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _type = v ?? 'casual'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              final title = _title.text.trim();
              if (title.isEmpty) return;
              Navigator.pop(
                context,
                PlanEventInput(title: title, occasionType: _type),
              );
            },
            child: const Text('Ekle'),
          ),
        ],
      ),
    );
  }
}

class _DayPlanCard extends StatelessWidget {
  const _DayPlanCard({
    required this.day,
    required this.items,
    required this.onShowAlternatives,
    this.busy = false,
  });

  final PlanDay day;
  final Map<int, ClothingItem> items;
  final ValueChanged<PlanSlot> onShowAlternatives;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${day.weekday} · ${_dayLabel(day.date)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (day.weatherHeadline != null)
                  Flexible(
                    child: Text(
                      day.weatherHeadline!,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: context.colors.slate,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
            for (final slot in day.slots) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    slot.combined ? Icons.join_inner : Icons.event_outlined,
                    size: 16,
                    color: context.colors.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      slot.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (slot.fixed)
                    const _SlotTag(
                      icon: Icons.lock_outline,
                      text: 'Ayırdığın kombin',
                    )
                  else if (slot.updated)
                    const _SlotTag(icon: Icons.autorenew, text: 'Güncellendi'),
                ],
              ),
              if (slot.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    slot.note!,
                    style: TextStyle(
                      color: context.colors.warning,
                      fontSize: 12,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (slot.chosen == null)
                Text(
                  'Bu gün için giyilebilecek kombin çıkmadı. Dolabına uygun '
                  'parça ekle ya da kirlileri yıka.',
                  style: TextStyle(
                    color: context.colors.warning,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else
                _OptionView(option: slot.chosen!, items: items),
              if (!slot.fixed)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: slot.alternatives.isEmpty || busy
                        ? null
                        : () => onShowAlternatives(slot),
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: Text(
                      'Alternatifleri gör (${slot.alternatives.length})',
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SlotTag extends StatelessWidget {
  const _SlotTag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: context.colors.accent),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: context.colors.accent,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionView extends StatelessWidget {
  const _OptionView({required this.option, required this.items});

  final PlanOption option;
  final Map<int, ClothingItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ThumbRow(ids: option.itemIds, items: items),
            ),
            const SizedBox(width: 8),
            _ScoreBadge(score: option.score),
          ],
        ),
        if (option.reasons.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final r in option.reasons.take(2))
            Text(
              '• $r',
              style: TextStyle(color: context.colors.slate, fontSize: 12.5),
            ),
        ],
      ],
    );
  }
}

class _ThumbRow extends StatelessWidget {
  const _ThumbRow({required this.ids, required this.items});

  final List<int> ids;
  final Map<int, ClothingItem> items;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final id in ids)
          if (items[id] != null)
            ClothingThumb(item: items[id]!, width: 56, height: 68),
      ],
    );
  }
}

class _ScoreBadge extends StatelessWidget {
  const _ScoreBadge({required this.score});
  final double score;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.colors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.colors.line),
      ),
      child: Text(
        '%${(score * 100).round()}',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
  }
}

/// +1 öneri: hiç (ya da uzun süredir) giyilmemiş bir parçayla kombin.
class _BonusCard extends StatelessWidget {
  const _BonusCard({
    required this.bonus,
    required this.items,
    required this.onAdd,
  });

  final PlanBonus bonus;
  final Map<int, ClothingItem> items;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Sparkle(
      count: 4,
      seed: 3,
      color: context.colors.planEnd,
      maxSize: 9,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.colors.planEnd, width: 1.6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    gradient: context.colors.planGradient,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+1 öneri',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: context.colors.onPlan,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bonus.neverWorn
                        ? 'Hiç giymediğin bir parça'
                        : 'Uzun süredir giymediğin bir parça',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(bonus.message, style: const TextStyle(height: 1.35)),
            const SizedBox(height: 10),
            _OptionView(option: bonus.option, items: items),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: const Text('Planıma ekle'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
