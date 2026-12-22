import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/app_refresh.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';

/// Öneri kartındaki beğendim / beğenmedim düğmeleri.
///
/// Beğendim: benzer kombinler öne çıkar, tarz profilin beslenir.
/// Beğenmedim: bu kombin bir daha önerilmez, kart listeden kalkar
/// (bildirimdeki "Geri al" ile geri alınabilir).
class OutfitFeedbackButtons extends StatefulWidget {
  const OutfitFeedbackButtons({
    super.key,
    required this.clothingIds,
    this.initiallyLiked = false,
    this.onDisliked,
    this.repository,
  });

  final List<int> clothingIds;
  final bool initiallyLiked;
  final VoidCallback? onDisliked;
  final OutfitRepository? repository;

  @override
  State<OutfitFeedbackButtons> createState() => _OutfitFeedbackButtonsState();
}

class _OutfitFeedbackButtonsState extends State<OutfitFeedbackButtons> {
  late final OutfitRepository _repo = widget.repository ?? OutfitRepository();
  late bool _liked = widget.initiallyLiked;
  bool _busy = false;

  Future<void> _send(bool? value) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final before = _liked;
    setState(() {
      _busy = true;
      _liked = value == true;
    });
    try {
      await _repo.feedback(widget.clothingIds, value);
      if (value == false) {
        widget.onDisliked?.call();
        messenger.showSnackBar(SnackBar(
          content: const Text('Anladım, bu kombini bir daha önermeyeceğim.'),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () async {
              try {
                await _repo.feedback(widget.clothingIds, null);
                AppRefresh.suggestions.value++;
              } catch (_) {}
            },
          ),
        ));
      } else if (value == true) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Not aldım! Benzer kombinleri daha çok önereceğim.'),
        ));
      }
    } catch (e) {
      if (mounted) setState(() => _liked = before);
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: _liked ? 'Beğenmekten vazgeç' : 'Beğendim',
          visualDensity: VisualDensity.compact,
          icon: Icon(_liked ? Icons.thumb_up : Icons.thumb_up_outlined),
          color: _liked ? context.colors.accent : context.colors.slate,
          onPressed: () => _send(_liked ? null : true),
        ),
        IconButton(
          tooltip: 'Beğenmedim',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.thumb_down_outlined),
          color: context.colors.slate,
          onPressed: () => _send(false),
        ),
      ],
    );
  }
}
