import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

class ClothingCard extends StatelessWidget {
  const ClothingCard({super.key, required this.item, this.onTap});

  final ClothingItem item;
  final VoidCallback? onTap;

  /// Palet varsa ilk üç rengi küçük noktalar olarak gösterir.
  List<Widget> _paletteDots(BuildContext context, Color fallback) {
    if (item.palette.isEmpty) {
      return [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: fallback,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.slate.withValues(alpha: 0.55)),
          ),
        ),
        const SizedBox(width: 6),
      ];
    }
    return [
      for (final p in item.palette.take(3)) ...[
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: p.color,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.slate.withValues(alpha: 0.55)),
          ),
        ),
        const SizedBox(width: 3),
      ],
      const SizedBox(width: 3),
    ];
  }

  Widget _image(BuildContext context, String? url, Color color, Color iconColor) {
    return Container(
      width: double.infinity,
      // Görsel varsa nötr zemin (arka planı silinmiş PNG net görünsün),
      // yoksa kıyafetin rengi
      color: url != null ? context.colors.tile : color,
      child: url != null
          ? Padding(
              padding: const EdgeInsets.all(8),
              child: Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                          strokeWidth: 2),
                    ),
                  );
                },
                errorBuilder: (_, _, _) => Center(
                  child: Icon(Icons.broken_image_outlined,
                      size: 40, color: context.colors.onTile),
                ),
              ),
            )
          : Icon(Icons.checkroom, size: 52, color: iconColor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = item.color ?? context.colors.line;
    final isLight =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light;
    final iconColor = isLight ? context.colors.onTile : Colors.white;
    final url = item.imageUrlFor(ApiClient.baseUrl);

    return Material(
      color: context.colors.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: context.colors.card,
            border: Border.all(color: context.colors.line.withValues(alpha: 0.7)),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _image(context, url, color, iconColor),
                    if (!item.isWearable)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: _StatusBadge(dirty: item.isDirty),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoryLabel(item.category),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        ..._paletteDots(context, color),
                        Expanded(
                          child: Text(
                            [
                              if (item.colorName != null) item.colorName!,
                              if (item.pattern != null &&
                                  item.pattern != 'duz' &&
                                  item.pattern != 'bilinmiyor')
                                patternLabel(item.pattern),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Giyilmeye hazır olmayan parçanın görsel üstündeki işareti.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.dirty});

  final bool dirty;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: context.colors.warningSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        dirty ? 'Kirli' : 'Ütü gerek',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: context.colors.warning,
        ),
      ),
    );
  }
}
