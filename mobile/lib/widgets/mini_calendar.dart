import 'package:flutter/material.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/widgets/sparkle.dart';

/// Ay görünümünde mini takvim: olaylı günlerde nokta, bugün vurgulu,
/// seçili gün işaretli. Ana sayfa ve takvim sayfası ortak kullanır.
class MiniCalendar extends StatefulWidget {
  const MiniCalendar({
    super.key,
    required this.eventDates,
    this.onDaySelected,
    this.initialDate,
    this.plannedDates = const {},
    this.framed = true,
  });

  /// Kendi kart zeminiyle mi çizilsin (başka bir kartın içindeyse false).
  final bool framed;

  /// "Bu hafta ne giysem" ile planlanıp ayrılmış günler: renkli şerit ve
  /// parıltıyla vurgulanır.
  final Set<DateTime> plannedDates;

  /// Olay olan günler (saat sıfırlanmış yerel tarihler).
  final Set<DateTime> eventDates;

  final ValueChanged<DateTime>? onDaySelected;

  /// Başlangıçta seçili gün (varsayılan: bugün).
  final DateTime? initialDate;

  @override
  State<MiniCalendar> createState() => _MiniCalendarState();
}

class _MiniCalendarState extends State<MiniCalendar> {
  late DateTime _month;
  DateTime? _selected;

  static const _monthNames = [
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final initial = widget.initialDate ?? now;
    _selected = _day(initial);
    _month = DateTime(initial.year, initial.month);
  }

  @override
  void didUpdateWidget(MiniCalendar old) {
    super.didUpdateWidget(old);
    // Seçim dışarıdan değişince işaret de değişir; null bugüne döner.
    if (old.initialDate != widget.initialDate) {
      _selected = _day(widget.initialDate ?? DateTime.now());
    }
  }

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Widget build(BuildContext context) {
    final today = _day(DateTime.now());
    final firstWeekday = DateTime(
      _month.year,
      _month.month,
      1,
    ).weekday; // 1 = Pazartesi
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = firstWeekday - 1;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: widget.framed
          ? BoxDecoration(
              color: context.colors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.colors.line),
            )
          : null,
      child: Column(
        children: [
          // Başlık: ay + gezinme
          Row(
            children: [
              _NavButton(
                icon: Icons.chevron_left,
                onTap: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
              ),
              Expanded(
                child: Text(
                  '${_monthNames[_month.month - 1]} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppFonts.heading,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: context.colors.ink,
                  ),
                ),
              ),
              _NavButton(
                icon: Icons.chevron_right,
                onTap: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Gün başlıkları
          Row(
            children: [
              for (final d in const ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'])
                Expanded(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.colors.slate,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          // Gün ızgarası
          ...List.generate((leading + daysInMonth + 6) ~/ 7, (rowIndex) {
            return Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _cell(col, rowIndex, leading, daysInMonth, today),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _cell(
    int col,
    int rowIndex,
    int leading,
    int daysInMonth,
    DateTime today,
  ) {
    final dayNumber = rowIndex * 7 + col - leading + 1;
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 36);
    }

    final date = DateTime(_month.year, _month.month, dayNumber);
    final isToday = date == today;
    final isSelected = date == _selected;
    final hasEvent = widget.eventDates.contains(date);
    final planned = widget.plannedDates.contains(date);

    // Planlı günün açık şeridi üstünde koyu temada da koyu yazı gerekir.
    final textColor = planned ? context.colors.onPlan : context.colors.ink;

    Widget cell = SizedBox(
      height: 36,
      // Planlı günün ışıltısı çocuğunu daraltır; hücre genişliği korunur.
      width: double.infinity,
      // Rakam hücrenin ortasında; etkinlik noktası altına biner.
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? context.colors.ink : null,
              shape: BoxShape.circle,
              border: isToday && !isSelected
                  ? Border.all(color: textColor, width: 1.4)
                  : null,
            ),
            child: Text(
              '$dayNumber',
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected || isToday
                    ? FontWeight.w800
                    : FontWeight.w500,
                color: isSelected ? context.colors.background : textColor,
              ),
            ),
          ),
          if (hasEvent)
            Positioned(
              bottom: 0,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color:
                      planned ? context.colors.onPlan : context.colors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );

    if (planned) {
      // Planlı günler bitişik renkli bir şerit oluşturur; şeridin başı ve
      // sonu yuvarlak.
      final prev =
          widget.plannedDates.contains(
            date.subtract(const Duration(days: 1)),
          ) &&
          col > 0;
      final next =
          widget.plannedDates.contains(date.add(const Duration(days: 1))) &&
          col < 6;
      cell = Container(
        key: ValueKey('planned-${date.day}'),
        margin: const EdgeInsets.symmetric(vertical: 1),
        decoration: BoxDecoration(
          gradient: context.colors.planGradient,
          borderRadius: BorderRadius.horizontal(
            left: Radius.circular(prev ? 0 : 14),
            right: Radius.circular(next ? 0 : 14),
          ),
          boxShadow: [BoxShadow(color: context.colors.planGlow, blurRadius: 6)],
        ),
        child: Sparkle(seed: date.day, count: 2, maxSize: 6, child: cell),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() => _selected = date);
        widget.onDaySelected?.call(date);
      },
      child: cell,
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
      icon: Icon(icon, size: 20, color: context.colors.slate),
    );
  }
}
