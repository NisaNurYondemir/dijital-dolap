import 'package:flutter/material.dart';
import 'package:dijital_dolap/theme/app_theme.dart';

/// Kombin uyum puanı (genel + renk/desen/ortam çubukları) ve modelin
/// yorumları. Giyim geçmişi ayrıntısı ve dolap özeti önerilerinde kullanılır.
class ScoreSummary extends StatelessWidget {
  const ScoreSummary({
    super.key,
    required this.score,
    this.colorScore,
    this.patternScore,
    this.occasionScore,
    this.reasons = const [],
    this.maxReasons = 6,
  });

  final double score;
  final double? colorScore;
  final double? patternScore;
  final double? occasionScore;
  final List<String> reasons;
  final int maxReasons;

  static String verdict(double value) {
    if (value >= 0.85) return 'Mükemmel uyum';
    if (value >= 0.70) return 'İyi uyum';
    if (value >= 0.50) return 'Kabul edilebilir';
    return 'Zayıf uyum';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = (score * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.thread.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Uyum %$percent',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('★ ${verdict(score)}',
                style: text.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.slate,
                )),
          ],
        ),
        const SizedBox(height: 10),
        if (colorScore != null) _bar('Renk uyumu', colorScore!),
        if (patternScore != null) _bar('Desen uyumu', patternScore!),
        if (occasionScore != null && occasionScore! < 0.999)
          _bar('Ortama uygunluk', occasionScore!),
        if (reasons.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Modelin yorumları', style: text.titleSmall),
          const SizedBox(height: 4),
          for (final reason in reasons.take(maxReasons))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.auto_awesome,
                        size: 14, color: AppColors.thread),
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(reason, style: text.bodySmall)),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _bar(String label, double value) {
    final v = value.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: AppColors.slate)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 8,
                backgroundColor: AppColors.line,
                color: AppColors.oak,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 38,
            child: Text('%${(v * 100).round()}',
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                )),
          ),
        ],
      ),
    );
  }
}
