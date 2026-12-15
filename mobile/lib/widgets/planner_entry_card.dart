import 'package:flutter/material.dart';

import 'package:dijital_dolap/models/weekly_plan.dart';
import 'package:dijital_dolap/screens/weekly_planner_screen.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/widgets/sparkle.dart';

const _months = [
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

/// "Bu hafta ne giysem?" giriş kartı. Planlı bir hafta varsa altın
/// parıltıyla "haftan hazır" der.
class PlannerEntryCard extends StatelessWidget {
  const PlannerEntryCard({
    super.key,
    required this.planned,
    this.compact = false,
  });

  final PlannedDays planned;
  final bool compact;

  String _range((DateTime, DateTime) w) {
    final (a, b) = w;
    if (a.month == b.month) return '${a.day}–${b.day} ${_months[a.month - 1]}';
    return '${a.day} ${_months[a.month - 1]} – ${b.day} ${_months[b.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final week = planned.upcoming;
    final ready = week != null;
    final title = ready ? 'Haftan mükemmel planlandı' : 'Bu hafta ne giysem?';
    final subtitle = ready
        ? '${_range(week)} için kombinlerin ayrıldı ✨'
        : 'Etkinliklerini söyle, havaya ve tarzına göre 7 günü planlayayım';

    Widget card = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const WeeklyPlannerScreen())),
        child: Ink(
          padding: EdgeInsets.all(compact ? 12 : 16),
          decoration: BoxDecoration(
            gradient: ready
                ? SparkleColors.gradient
                : AppColors.weatherGradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: ready ? SparkleColors.glow : AppColors.shadow,
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(
                ready ? Icons.auto_awesome : Icons.calendar_view_week,
                color: ready ? AppColors.ink : Colors.white,
                size: compact ? 24 : 30,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: compact ? 14 : 16,
                        color: ready ? AppColors.ink : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: ready
                            ? AppColors.ink
                            : Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: ready ? AppColors.ink : Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
    if (ready) card = Sparkle(count: 5, seed: 11, maxSize: 9, child: card);
    return card;
  }
}
