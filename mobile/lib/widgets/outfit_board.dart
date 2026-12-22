import 'package:flutter/material.dart';

import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Kombinin parçalarını yatağa serilmiş gibi tek panoda gösterir.
///
/// Fotoğraflar kırpılmaz. Dış giyim solda, üst ve alt (ya da elbise) ortada,
/// aksesuar ve ayakkabı sağda durur; aynı türden birden çok parça varsa o
/// bölümü paylaşır. Hiçbir parça gizlenmez: fotoğrafı olmayanın yerine
/// renginde bir kutu çizilir.
class OutfitBoard extends StatelessWidget {
  const OutfitBoard({super.key, required this.items, this.height = 230});

  final List<ClothingItem> items;
  final double height;

  static List<(ClothingItem, Rect)> layout(
    List<ClothingItem> items,
    Size size,
  ) {
    List<ClothingItem> of(Set<String> mains) => [
      for (final i in items)
        if (mains.contains(i.effectiveMainCategory)) i,
    ];
    final outer = of(const {'dis'});
    final tops = of(const {'ust'});
    final whole = of(const {'tek'});
    final bottoms = of(const {'alt'});
    final shoes = of(const {'ayakkabi'});
    final placed = {...outer, ...tops, ...whole, ...bottoms, ...shoes};
    final small = [
      for (final i in items)
        if (!placed.contains(i)) i,
    ];

    final hasOuter = outer.isNotEmpty;
    final hasBody = tops.isNotEmpty || whole.isNotEmpty || bottoms.isNotEmpty;
    final hasSide = shoes.isNotEmpty || small.isNotEmpty;

    // Bölümlerin genişlik payları; olmayan bölümün yeri diğerlerine kalır.
    final columns = <(double, List<(double, List<ClothingItem>)>)>[
      if (hasOuter) (hasBody ? 0.37 : 0.5, [(1, outer)]),
      if (hasBody)
        (
          0.35,
          [
            if (tops.isNotEmpty) (1, tops),
            if (whole.isNotEmpty) (2, whole),
            if (bottoms.isNotEmpty) (1, bottoms),
          ],
        ),
      if (hasSide)
        (
          hasOuter ? 0.28 : 0.32,
          [
            if (small.isNotEmpty) (0.42, small),
            if (shoes.isNotEmpty) (0.58, shoes),
          ],
        ),
    ];
    const pad = 10.0;
    const gap = 6.0;
    final total = columns.fold<double>(0, (s, c) => s + c.$1);
    final width = size.width - 2 * pad - gap * (columns.length - 1);
    final height = size.height - 2 * pad;

    final out = <(ClothingItem, Rect)>[];
    var x = pad;
    for (final (share, rows) in columns) {
      final w = width * share / total;
      final weights = rows.fold<double>(0, (s, r) => s + r.$1);
      // Sütunda tek başına kalan ayakkabı ya da aksesuar bütün panoyu
      // kaplayıp kıyafetten büyük görünmesin.
      final alone =
          hasBody &&
          rows.length == 1 &&
          (identical(rows.first.$2, shoes) || identical(rows.first.$2, small));
      final h = alone ? height * 0.62 : height - gap * (rows.length - 1);
      var y = alone ? pad + height - h : pad;
      for (final (weight, group) in rows) {
        final rowHeight = h * weight / weights;
        out.addAll(_split(Rect.fromLTWH(x, y, w, rowHeight), group, gap));
        y += rowHeight + gap;
      }
      x += w + gap;
    }
    return out;
  }

  /// Aynı türden parçalar bölümü eşit gözlere ayırır.
  static Iterable<(ClothingItem, Rect)> _split(
    Rect area,
    List<ClothingItem> group,
    double gap,
  ) sync* {
    final n = group.length;
    if (n == 0) return;
    final cols = n == 1 || (n == 2 && area.height > area.width * 1.3)
        ? 1
        : (n <= 4 ? 2 : 3);
    final rows = (n / cols).ceil();
    final w = (area.width - gap * (cols - 1)) / cols;
    final h = (area.height - gap * (rows - 1)) / rows;
    for (var i = 0; i < n; i++) {
      yield (
        group[i],
        Rect.fromLTWH(
          area.left + (i % cols) * (w + gap),
          area.top + (i ~/ cols) * (h + gap),
          w,
          h,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: items.map((i) => categoryLabel(i.category)).join(', '),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: context.colors.tile,
          borderRadius: BorderRadius.circular(16),
        ),
        child: LayoutBuilder(
          builder: (_, box) => Stack(
            children: [
              for (final (item, rect) in layout(items, box.biggest))
                Positioned.fromRect(
                  key: ValueKey('board-${item.id}'),
                  rect: rect,
                  child: _Piece(item: item),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({required this.item});

  final ClothingItem item;

  @override
  Widget build(BuildContext context) {
    final url = item.imageUrlFor(ApiClient.baseUrl);
    if (url == null) return _placeholder(context);
    return Image.network(
      url,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      loadingBuilder: (_, child, progress) => progress == null
          ? child
          : const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
      errorBuilder: (context, _, _) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) {
    final color = item.color ?? context.colors.tile;
    final light =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light;
    return Center(
      child: AspectRatio(
        aspectRatio: 0.8,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: context.colors.onTile.withValues(alpha: 0.25),
            ),
          ),
          child: Icon(
            Icons.checkroom,
            color: light ? context.colors.onTile : Colors.white,
          ),
        ),
      ),
    );
  }
}
