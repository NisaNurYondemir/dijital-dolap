import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/score_summary.dart';

/// Bir parçanın (ör. hiç giymediğin bir parça) yer aldığı en yüksek puanlı
/// kombinler. Her biri tek dokunuşla Kombinlerim'e eklenebilir.
Future<void> showItemOutfitsSheet(
  BuildContext context, {
  required int clothingId,
  required String title,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ItemOutfitsSheet(clothingId: clothingId, title: title),
  );
}

class _ItemOutfitsSheet extends StatefulWidget {
  const _ItemOutfitsSheet({required this.clothingId, required this.title});

  final int clothingId;
  final String title;

  @override
  State<_ItemOutfitsSheet> createState() => _ItemOutfitsSheetState();
}

class _ItemOutfitsSheetState extends State<_ItemOutfitsSheet> {
  List<Outfit>? _outfits;
  String? _error;
  final Set<int> _saved = {};
  final Set<int> _saving = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final list = await OutfitRepository().withItem(widget.clothingId);
      if (mounted) setState(() => _outfits = list);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  Future<void> _save(int index, Outfit outfit) async {
    if (_saving.contains(index) || _saved.contains(index)) return;
    setState(() => _saving.add(index));
    try {
      await context.read<OutfitProvider>().saveOutfit([
        for (final c in outfit.clothes) c.id,
      ], fromSuggestion: true);
      if (!mounted) return;
      setState(() => _saved.add(index));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Kombinlerim\'e eklendi')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _saving.remove(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final outfits = _outfits;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('${widget.title} ile en iyi kombinler', style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Bu parçanın yer aldığı en yüksek puanlı kombinler. '
            'Beğendiğini Kombinlerim\'e ekleyebilirsin.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 14),
          if (outfits == null && _error == null)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Column(
              children: [
                Text(_error!, textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: const Text('Tekrar dene')),
              ],
            )
          else if (outfits!.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Bu parçayla kombin kurulamadı. Tamamlayacak temiz parça '
                '(ör. üst için alt) eklediğinde öneriler çıkar.',
                style: text.bodyMedium,
              ),
            )
          else
            for (final (i, o) in outfits.indexed) _card(i, o),
        ],
      ),
    );
  }

  Widget _card(int index, Outfit outfit) {
    final saved = _saved.contains(index);
    final saving = _saving.contains(index);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: index == 0 ? context.colors.accent : context.colors.line,
          width: index == 0 ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${index + 1}. kombin',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: outfit.clothes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final item = outfit.clothes[i];
                final highlight = item.id == widget.clothingId;
                return Column(
                  children: [
                    Container(
                      decoration: highlight
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: context.colors.accent,
                                width: 2,
                              ),
                            )
                          : null,
                      child: ClothingThumb(item: item, width: 60, height: 70),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      categoryLabel(item.category),
                      style: const TextStyle(fontSize: 10.5),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          ScoreSummary(
            score: outfit.score ?? 0,
            colorScore: outfit.colorScore,
            patternScore: outfit.patternScore,
            occasionScore: outfit.occasionScore,
            reasons: outfit.reasons,
            maxReasons: 3,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: saved
                ? OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Kombinlerim\'e eklendi'),
                  )
                : FilledButton.icon(
                    onPressed: saving ? null : () => _save(index, outfit),
                    icon: saving
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.colors.slate,
                            ),
                          )
                        : const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('Kombinlerime ekle'),
                  ),
          ),
        ],
      ),
    );
  }
}
