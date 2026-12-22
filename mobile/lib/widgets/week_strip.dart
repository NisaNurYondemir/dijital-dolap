import 'package:flutter/material.dart';

import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/widgets/mini_calendar.dart';

/// Ana sayfadaki tek satırlık hafta. Alttaki ok tüm ayı açıp kapatır.
class WeekStrip extends StatefulWidget {
  const WeekStrip({
    super.key,
    required this.selected,
    required this.onDaySelected,
    this.eventDates = const {},
    this.plannedDates = const {},
  });

  final DateTime selected;
  final ValueChanged<DateTime> onDaySelected;
  final Set<DateTime> eventDates;
  final Set<DateTime> plannedDates;

  @override
  State<WeekStrip> createState() => _WeekStripState();
}

class _WeekStripState extends State<WeekStrip> {
  static const _names = ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'];

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      child: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _open
                ? MiniCalendar(
                    framed: false,
                    eventDates: widget.eventDates,
                    plannedDates: widget.plannedDates,
                    initialDate: widget.selected,
                    onDaySelected: widget.onDaySelected,
                  )
                : _week(context),
          ),
          Tooltip(
            message: _open ? 'Haftaya dön' : 'Bütün ayı göster',
            child: InkWell(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(18),
              ),
              onTap: () => setState(() => _open = !_open),
              child: SizedBox(
                width: double.infinity,
                height: 28,
                child: Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: context.colors.slate,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _week(BuildContext context) {
    final s = widget.selected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              // Gün, takvim aritmetiğiyle bulunur (yaz saati kaydırmaz).
              child: _day(
                context,
                _names[i],
                DateTime(s.year, s.month, s.day - (s.weekday - 1) + i),
              ),
            ),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, String name, DateTime day) {
    final c = context.colors;
    final now = DateTime.now();
    final isToday = day == DateTime(now.year, now.month, now.day);
    final selected = day == widget.selected;
    final planned = widget.plannedDates.contains(day);
    return InkWell(
      key: ValueKey('week-${day.month}-${day.day}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => widget.onDaySelected(day),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          children: [
            Text(
              name,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                color: isToday ? c.ink : c.slate,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? c.ink : null,
                gradient: !selected && planned ? c.planGradient : null,
                border: isToday && !selected
                    ? Border.all(color: c.ink, width: 1.4)
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? c.background
                      : planned
                      ? c.onPlan
                      : c.ink,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.eventDates.contains(day)
                    ? c.accent
                    : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
