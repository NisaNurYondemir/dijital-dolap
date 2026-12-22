import 'package:flutter/material.dart';

import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/theme/app_theme.dart';

/// Kombin kartının tek satırlık özeti: uyum yüzdesi ve ilk neden.
/// Puanın dökümü ve bütün nedenler kombinin ayrıntı sayfasındadır.
class OutfitHeadline extends StatelessWidget {
  const OutfitHeadline({super.key, required this.outfit});

  final Outfit outfit;

  /// Ayrılma bilgisi zaten rozette yazıyorsa nedenlerde tekrarlanmaz.
  static String? firstReason(Outfit outfit) {
    for (final r in outfit.reasons) {
      if (outfit.reservedEvent == null || !r.startsWith('Bu kombin ')) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final percent = outfit.scorePercent;
    final reason = firstReason(outfit);
    if (percent == null && reason == null) return const SizedBox.shrink();
    return Row(
      children: [
        if (percent != null) ...[
          Text(
            '%$percent uyum',
            style: TextStyle(
              fontFamily: AppFonts.heading,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: context.colors.ink,
            ),
          ),
          const SizedBox(width: 10),
        ],
        if (reason != null)
          Expanded(
            child: Text(
              reason,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: context.colors.slate),
            ),
          ),
      ],
    );
  }
}
