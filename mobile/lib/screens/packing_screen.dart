import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/packing_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/packing.dart';
import 'package:dijital_dolap/providers/weather_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';

const _weekdays = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _months = [
  'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
  'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
];

String _dayLabel(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${_weekdays[d.weekday - 1]}';

/// Valiz hazırla: "3 gün İstanbul" -> hava ve takvime göre az parçalı liste.
class PackingScreen extends StatefulWidget {
  const PackingScreen({super.key, this.repository});

  final PackingRepository? repository;

  @override
  State<PackingScreen> createState() => _PackingScreenState();
}

class _PackingScreenState extends State<PackingScreen> {
  late final PackingRepository _repo = widget.repository ?? PackingRepository();
  final _text = TextEditingController();
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  PackingPlan? _plan;
  bool _loading = false;
  String? _error;
  final Set<String> _checked = {};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Yola çıkış günü',
    );
    if (picked != null) setState(() => _start = picked);
  }

  Future<void> _prepare() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Örneğin “3 gün İstanbul” yaz.');
      return;
    }
    FocusScope.of(context).unfocus();
    final city = context.read<WeatherProvider>().city;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plan = await _repo.plan(
        text,
        startDate: _start,
        latitude: city?.latitude,
        longitude: city?.longitude,
      );
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _checked.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Valiz hazırla')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            'Nereye, kaç günlüğüne gidiyorsun? Hava durumuna ve takvimindeki '
            'etkinliklere göre az parçayla çok kombin çıkaran bir liste hazırlarım.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _prepare(),
            decoration: const InputDecoration(
              labelText: 'Gezi',
              hintText: '3 gün İstanbul',
              prefixIcon: Icon(Icons.luggage_outlined),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text('Çıkış: ${_dayLabel(_start)}'),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _loading ? null : _prepare,
                icon: _loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Hazırla'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: context.colors.danger)),
          ],
          if (plan != null) ..._result(context, plan),
        ],
      ),
    );
  }

  List<Widget> _result(BuildContext context, PackingPlan plan) {
    final title = [
      ?plan.city,
      '${plan.days} gün',
      '${_dayLabel(plan.startDate)} – ${_dayLabel(plan.endDate)}',
    ].join(' · ');
    return [
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: context.colors.heroGradient,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15)),
            const SizedBox(height: 6),
            Text(plan.summary,
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92), fontSize: 13)),
          ],
        ),
      ),
      for (final w in plan.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 18, color: context.colors.warning),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(w, style: Theme.of(context).textTheme.bodySmall)),
            ],
          ),
        ),
      const SizedBox(height: 18),
      Text('Valize girecekler', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final item in plan.items)
            _CheckThumb(
              label: categoryLabel(item.category),
              checked: _checked.contains('i${item.id}'),
              onTap: () => setState(() {
                final key = 'i${item.id}';
                _checked.contains(key) ? _checked.remove(key) : _checked.add(key);
              }),
              child: ClothingThumb(item: item, width: 72, height: 88),
            ),
        ],
      ),
      const SizedBox(height: 18),
      Text('Unutma', style: Theme.of(context).textTheme.titleLarge),
      for (final e in plan.extras)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _checked.contains('e$e'),
          onChanged: (_) => setState(() {
            final key = 'e$e';
            _checked.contains(key) ? _checked.remove(key) : _checked.add(key);
          }),
          title: Text(e),
        ),
      const SizedBox(height: 12),
      Text('Gün gün kombinler', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      for (final day in plan.dayPlans) _DayCard(day: day, plan: plan),
    ];
  }
}

class _CheckThumb extends StatelessWidget {
  const _CheckThumb({
    required this.label,
    required this.checked,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool checked;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Stack(
              children: [
                Opacity(opacity: checked ? 0.45 : 1, child: child),
                if (checked)
                  Positioned.fill(
                    child: Center(
                      child: Icon(Icons.check_circle,
                          color: context.colors.success, size: 30),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.plan});
  final PackingDay day;
  final PackingPlan plan;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final id in day.itemIds) ?plan.itemById(id),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_dayLabel(day.date),
                  style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              if (day.weather != null)
                Flexible(
                  child: Text(day.weather!,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ),
          if (day.events.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Etkinlik: ${day.events.join(', ')}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: context.colors.accent)),
          ],
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text(day.note ?? 'Bu gün için kombin çıkmadı',
                style: Theme.of(context).textTheme.bodySmall)
          else
            SizedBox(
              height: 88,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) =>
                    ClothingThumb(item: items[i], width: 70, height: 88),
              ),
            ),
        ],
      ),
    );
  }
}
