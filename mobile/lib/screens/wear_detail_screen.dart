import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/wear_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/score_summary.dart';

/// Giyim geçmişindeki bir kombinin ayrıntısı: giyilen parçalar tek tek,
/// kombinin uyum puanları ve modelin yorumları. Dolaptan sonradan silinen
/// parçalar "kaldırıldı" olarak işaretlenir.
class WearDetailScreen extends StatefulWidget {
  const WearDetailScreen({super.key, required this.entry, this.title});

  final WearEntry entry;
  final String? title;

  @override
  State<WearDetailScreen> createState() => _WearDetailScreenState();
}

class _WearDetailScreenState extends State<WearDetailScreen> {
  WearDetail? _detail;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await WearRepository().getDetail(widget.entry.id);
      if (mounted) setState(() => _detail = d);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final detail = _detail;
    final entry = detail?.entry ?? widget.entry;
    final group =
        context.watch<OccasionProvider>().byId(entry.occasionGroupId);
    final occasion = group?.label ?? entry.occasion;
    final removed = detail?.removedIds ??
        {for (final c in entry.clothes) if (c.isRemoved) c.id};

    final info = <String>[
      ?widget.title,
      ?occasion,
      if (entry.weatherTemp != null)
        '${entry.weatherTemp!.round()}°C'
            '${entry.weatherCondition != null ? ' ${entry.weatherCondition}' : ''}',
      if (entry.comfort != null) entry.comfortLabel,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.outfitName?.isNotEmpty == true
            ? detail!.outfitName!
            : 'Kombin ayrıntısı'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (info.isNotEmpty)
              Text(info.join(' · '),
                  style: text.bodyMedium?.copyWith(color: AppColors.slate)),
            if (entry.hasRating) ...[
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 1; i <= 5; i++)
                  Icon(
                    i <= entry.rating!
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 22,
                    color: i <= entry.rating!
                        ? AppColors.thread
                        : AppColors.slate,
                  ),
                const SizedBox(width: 6),
                Text('Senin puanın', style: text.bodySmall),
              ]),
            ],
            if (entry.note?.isNotEmpty == true) ...[
              const SizedBox(height: 6),
              Text('“${entry.note!}”', style: text.bodySmall),
            ],
            const SizedBox(height: 14),
            _card(
              child: detail == null
                  ? (_error != null
                      ? Column(children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                              onPressed: _load,
                              child: const Text('Tekrar dene')),
                        ])
                      : const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                              child:
                                  CircularProgressIndicator(strokeWidth: 2)),
                        ))
                  : detail.score == null
                      ? Text(
                          'Tek parça giyildiği için uyum puanı hesaplanmadı.',
                          style: text.bodySmall)
                      : ScoreSummary(
                          score: detail.score!,
                          colorScore: detail.colorScore,
                          patternScore: detail.patternScore,
                          occasionScore: detail.occasionScore,
                          reasons: detail.reasons,
                          maxReasons: 10,
                        ),
            ),
            const SizedBox(height: 18),
            Text('Giydiğin parçalar (${entry.clothes.length})',
                style: text.titleMedium),
            const SizedBox(height: 8),
            for (final item in entry.clothes)
              _PieceTile(item: item, removed: removed.contains(item.id)),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );
}

class _PieceTile extends StatelessWidget {
  const _PieceTile({required this.item, required this.removed});

  final ClothingItem item;
  final bool removed;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final details = [
      if (item.colorName != null) item.colorName!,
      if (item.pattern != null && item.pattern != 'bilinmiyor')
        patternLabel(item.pattern),
      seasonLabel(item.season),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: removed ? AppColors.line.withValues(alpha: 0.35) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Opacity(
            opacity: removed ? 0.5 : 1,
            child: ClothingThumb(item: item, width: 72, height: 86),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(categoryLabel(item.category), style: text.titleMedium),
                const SizedBox(height: 2),
                Text(details.join(' · '), style: text.bodySmall),
                if (removed) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.remove_circle_outline,
                            size: 14, color: Colors.redAccent),
                        SizedBox(width: 4),
                        Text('Bu parça dolabından kaldırıldı',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.redAccent,
                            )),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
