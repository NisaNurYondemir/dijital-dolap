import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/dashboard.dart';
import 'package:dijital_dolap/models/style_profile.dart';
import 'package:dijital_dolap/providers/dashboard_provider.dart';
import 'package:dijital_dolap/providers/style_profile_provider.dart';
import 'package:dijital_dolap/screens/declutter_screen.dart';
import 'package:dijital_dolap/utils/hsl_color.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/widgets/item_outfits_sheet.dart';

/// Dolap özeti: sayaçlar, mevsim/kategori dağılımı, en çok giyilenler,
/// hiç giyilmeyenler ve kısa Türkçe içgörüler.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DashboardProvider>().load();
      context.read<StyleProfileProvider>().load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DashboardProvider>();
    final d = p.data;
    final style = context.watch<StyleProfileProvider>().profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Dolap Özeti')),
      body: p.loading
          ? const Center(child: CircularProgressIndicator())
          : p.error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(p.error!),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => p.load(),
                    icon: const Icon(Icons.refresh_outlined),
                    label: const Text('Tekrar dene'),
                  ),
                ],
              ),
            )
          : d == null
          ? const SizedBox.shrink()
          : _DashboardView(d, style),
    );
  }
}

class _DashboardView extends StatelessWidget {
  const _DashboardView(this.d, this.style);

  final WardrobeDashboard d;
  final StyleProfile? style;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── İçgörüler ─────────────────────────────────────────────────────
          if (d.insightLines.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: context.colors.heroGradient,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow,
                    blurRadius: 12,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.tips_and_updates_outlined,
                        size: 18,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Dolabın hakkında',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...d.insightLines.map(
                    (line) => Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              line,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          // ── Tarz profili ────────────────────────────────────────────────
          if (style != null) ...[_StyleCard(style), const SizedBox(height: 18)],
          // ── Sayaçlar ──────────────────────────────────────────────────────
          Row(
            children: [
              _Counter(d.totals.items, 'Parça'),
              const SizedBox(width: 10),
              _Counter(d.totals.wearable, 'Giyilebilir'),
              const SizedBox(width: 10),
              _Counter(d.totals.dirty, 'Yıkamada'),
              const SizedBox(width: 10),
              _Counter(d.totals.ironing, 'Ütü bekleyen'),
            ],
          ),
          if (d.activeShare90 != null && d.totals.items > 0) ...[
            const SizedBox(height: 12),
            _ActiveShareCard(d.activeShare90!),
          ],
          const SizedBox(height: 18),
          // ── Renk dağılımı ─────────────────────────────────────────────────
          if (d.colors.isNotEmpty) ...[
            _SectionTitle('Renk dağılımı'),
            const SizedBox(height: 10),
            _ColorBars(d.colors),
            const SizedBox(height: 18),
          ],
          // ── Mevsim dağılımı ───────────────────────────────────────────────
          _SectionTitle('Mevsime göre dağılım'),
          const SizedBox(height: 10),
          _SeasonBars(d.bySeason),
          const SizedBox(height: 18),
          // ── Amaç kullanımı ────────────────────────────────────────────────
          if (d.occasionUsage.isNotEmpty) ...[
            _SectionTitle('Nereye giyiyorsun?'),
            const SizedBox(height: 10),
            ...d.occasionUsage.map((o) => _OccasionRow(o, d.totals.wearTotal)),
            const SizedBox(height: 18),
          ],
          // ── En çok giyilenler ────────────────────────────────────────────
          if (d.topWorn.isNotEmpty) ...[
            _SectionTitle('En çok giydiğin parçalar'),
            const SizedBox(height: 10),
            ...d.topWorn.map((e) => _TopWornTile(e)),
            const SizedBox(height: 18),
          ],
          // ── En az giyilenler ─────────────────────────────────────────────
          if (d.leastWorn.isNotEmpty) ...[
            _SectionTitle('En az giydiğin parçalar'),
            const SizedBox(height: 10),
            ...d.leastWorn.map((e) => _TopWornTile(e)),
            const SizedBox(height: 18),
          ],
          // ── 3 aydır giyilmeyenler ────────────────────────────────────────
          if (d.longUnworn.isNotEmpty) ...[
            _SectionTitle('3 aydır giymediklerin'),
            const SizedBox(height: 10),
            ...d.longUnworn.take(8).map((e) => _UnwornTile(e)),
            const SizedBox(height: 8),
          ],
          _DeclutterEntry(count: d.longUnworn.length),
          const SizedBox(height: 18),
          // ── Hiç giyilmeyenler ────────────────────────────────────────────
          if (d.neverWorn.isNotEmpty) ...[
            _SectionTitle('Hiç giymediğin parçalar'),
            const SizedBox(height: 10),
            ...d.neverWorn.map((e) => _NeverWornChip(e)),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Theme.of(context).textTheme.titleLarge);
  }
}

class _Counter extends StatelessWidget {
  const _Counter(this.value, this.label);
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.line.withValues(alpha: 0.7)),
          boxShadow: [
            BoxShadow(
              color: context.colors.shadow,
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonBars extends StatelessWidget {
  const _SeasonBars(this.data);
  final List<SeasonCount> data;

  @override
  Widget build(BuildContext context) {
    final max = data.fold<int>(1, (m, s) => m > s.count ? m : s.count);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(context),
      child: Column(
        children: [
          for (final s in data) ...[
            Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    kSeasonLabels[s.season] ?? s.season,
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: s.count / max,
                      minHeight: 10,
                      backgroundColor: context.colors.background,
                      color: context.colors.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 24,
                  child: Text(
                    '${s.count}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: context.colors.card,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: context.colors.line.withValues(alpha: 0.7)),
  boxShadow: [
    BoxShadow(color: context.colors.shadow, blurRadius: 10, offset: Offset(0, 4)),
  ],
);

class _OccasionRow extends StatelessWidget {
  const _OccasionRow(this.usage, this.totalWears);
  final OccasionUsage usage;
  final int totalWears;

  @override
  Widget build(BuildContext context) {
    final ratio = totalWears > 0
        ? (usage.wears / totalWears).clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(
            usage.emoji != null && usage.emoji!.isNotEmpty
                ? Icons.label_outline
                : Icons.label_outline,
            size: 18,
            color: context.colors.slate,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 90,
            child: Text(
              usage.name,
              style: Theme.of(context).textTheme.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 10,
                backgroundColor: context.colors.background,
                color: context.colors.accent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 88,
            child: Text(
              '${usage.wears} giyim${usage.avgRating != null ? ' · ★${usage.avgRating!.toStringAsFixed(1)}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopWornTile extends StatelessWidget {
  const _TopWornTile(this.item);
  final WornItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          SizedBox(width: 52, height: 52, child: _ItemImage(item.imagePath)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  categoryLabel(item.category),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (item.colorName != null && item.colorName!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.colorName!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${item.wearCount} kez',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (item.avgRating != null)
                Text(
                  '★ ${item.avgRating!.toStringAsFixed(1)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemImage extends StatelessWidget {
  const _ItemImage(this.path);
  final String? path;

  @override
  Widget build(BuildContext context) {
    if (path == null || path!.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: context.colors.background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.checkroom, color: context.colors.slate),
      );
    }
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.colors.tile,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Image.network(
        '${ApiClient.baseUrl}/${path!.replaceAll('\\', '/').replaceFirst(RegExp('^/'), '')}',
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => Icon(
          Icons.broken_image_outlined,
          color: context.colors.onTile,
        ),
      ),
    );
  }
}

class _NeverWornChip extends StatelessWidget {
  const _NeverWornChip(this.item);
  final NeverWornItem item;

  @override
  Widget build(BuildContext context) {
    // Dokununca bu parçanın yer aldığı en iyi 3 kombin açılır.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showItemOutfitsSheet(
        context,
        clothingId: item.id,
        title: [categoryLabel(item.category), ?item.colorName].join(' · '),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: _cardDecoration(context),
        child: Row(
          children: [
            SizedBox(width: 44, height: 44, child: _ItemImage(item.imagePath)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    categoryLabel(item.category),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    item.daysInWardrobe != null
                        ? 'Dolabında ${item.daysInWardrobe} gündür ama hiç giymedin'
                        : 'Henüz hiç giyilmedi',
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (item.dirtyOrIroning)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(
                  Icons.local_laundry_service_outlined,
                  size: 18,
                  color: context.colors.warning,
                ),
              ),
            Padding(
              padding: EdgeInsets.only(left: 6),
              child: Text(
                'Kombin gör',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.colors.accent,
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: context.colors.accent),
          ],
        ),
      ),
    );
  }
}

/// Tarz profili karti: giyim gecmisinden ogrenilen tercihler.
class _StyleCard extends StatelessWidget {
  const _StyleCard(this.s);

  final StyleProfile? s;

  @override
  Widget build(BuildContext context) {
    final style = s;
    if (style == null) return const SizedBox.shrink();
    final chips = <_Pill>[
      for (final c in style.topCategories.take(3))
        _Pill(categoryLabel(c.name), '%${(c.share * 100).round()}'),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.line.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: context.colors.shadow,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: context.colors.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  style.confidenceLabel,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                style.wearTotal > 0 ? '${style.wearTotal} giyim' : 'yeni',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...style.summary.map(
            (line) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(
                    child: Text(
                      line,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: chips),
          ],
          if (style.signaturePair != null) ...[
            const SizedBox(height: 10),
            Text(
              'İmza kombin: '
              '${style.signaturePair!.top} + ${style.signaturePair!.alt}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, [this.badge]);
  final String label;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.colors.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text.rich(
        TextSpan(
          text: label,
          children: [
            if (badge != null)
              TextSpan(
                text: '  $badge',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: context.colors.accent,
                ),
              ),
          ],
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}


/// "Son 3 ayda dolabının %40'ını giydin" kartı.
class _ActiveShareCard extends StatelessWidget {
  const _ActiveShareCard(this.share);
  final double share;

  @override
  Widget build(BuildContext context) {
    final pct = (share * 100).round();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: share.clamp(0.0, 1.0),
                  strokeWidth: 6,
                  backgroundColor: context.colors.background,
                  color: context.colors.accent,
                ),
                Text('%$pct',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Son 3 ayda dolabının %$pct\'ini en az bir kez giydin.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// Renk dağılımı: tek şerit + renk adı, sayı ve yüzde listesi.
class _ColorBars extends StatelessWidget {
  const _ColorBars(this.colors);
  final List<ColorShare> colors;

  @override
  Widget build(BuildContext context) {
    final total = colors.fold<int>(0, (t, c) => t + c.count);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 18,
              child: Row(
                children: [
                  for (final c in colors)
                    Expanded(
                      flex: c.count == 0 ? 1 : c.count,
                      child: Container(
                        decoration: BoxDecoration(
                          color: colorFromHsl(c.color),
                          border: Border(
                            right: BorderSide(color: context.colors.card, width: 1),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final c in colors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: colorFromHsl(c.color),
                      shape: BoxShape.circle,
                      border: Border.all(color: context.colors.line),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(c.name,
                        style: Theme.of(context).textTheme.bodyMedium),
                  ),
                  Text(
                    '${c.count} parça · %${total == 0 ? 0 : (c.share * 100).round()}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _UnwornTile extends StatelessWidget {
  const _UnwornTile(this.item);
  final UnwornItem item;

  @override
  Widget build(BuildContext context) {
    final title = [categoryLabel(item.category), ?item.colorName].join(' · ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showItemOutfitsSheet(
        context,
        clothingId: item.id,
        title: title,
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: _cardDecoration(context),
        child: Row(
          children: [
            SizedBox(width: 44, height: 44, child: _ItemImage(item.imagePath)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    item.message,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: context.colors.warning),
                  ),
                ],
              ),
            ),
            Text(
              'Kombin gör',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.colors.accent,
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: context.colors.accent),
          ],
        ),
      ),
    );
  }
}

/// Elden çıkar (bağış) ekranına giriş kartı.
class _DeclutterEntry extends StatelessWidget {
  const _DeclutterEntry({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.successSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const DeclutterScreen()),
          );
          if (context.mounted) context.read<DashboardProvider>().load();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.volunteer_activism_outlined,
                  color: context.colors.success),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Elden çıkar ve bağışla',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      count > 0
                          ? 'Giymediğin parçalar başka birinin dolabında yeniden hayat bulabilir.'
                          : 'Uzun süre giymediğin parçalar için bağış önerileri.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.success),
            ],
          ),
        ),
      ),
    );
  }
}
