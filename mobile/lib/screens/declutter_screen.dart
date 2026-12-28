import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/data/insights_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/declutter.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/item_outfits_sheet.dart';

/// Elden çıkar: uzun süredir giyilmeyen, sevilmeyen ya da benzeri çok olan
/// parçalar için bağış / satış / geri dönüşüm önerisi.
class DeclutterScreen extends StatefulWidget {
  const DeclutterScreen({super.key, this.repository});

  final InsightsRepository? repository;

  @override
  State<DeclutterScreen> createState() => _DeclutterScreenState();
}

class _DeclutterScreenState extends State<DeclutterScreen> {
  late final InsightsRepository _repo =
      widget.repository ?? InsightsRepository();
  DeclutterData? _data;
  String? _error;
  bool _loading = true;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.declutter();
      if (!mounted) return;
      setState(() => _data = data);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _act(DeclutterCandidate item, String action) async {
    setState(() => _busy.add(item.id));
    try {
      final removed = await _repo.act(item.id, action);
      if (!mounted) return;
      final data = _data!;
      setState(() {
        _data = DeclutterData(
          candidates: [
            for (final c in data.candidates)
              if (c.id != item.id) c,
          ],
          removed: removed ?? data.removed,
          snoozeDays: data.snoozeDays,
        );
      });
      final text = switch (action) {
        'tut' => 'Tamam, ${data.snoozeDays} gün bu parçayı önermeyeceğim.',
        'bagis' =>
          'Teşekkürler! Parça dolabından çıkarıldı; bağış sayacına eklendi.',
        'satis' => 'Parça dolabından çıkarıldı; ikinci el sayacına eklendi.',
        _ => 'Parça dolabından çıkarıldı; geri dönüşüm sayacına eklendi.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  Future<void> _askRemove(DeclutterCandidate item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Bu parça dolabından çıkarılacak. Yer aldığı kayıtlı kombinler '
                'de silinecek. Giyim geçmişin korunur. Bu işlem geri alınamaz.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.volunteer_activism_outlined),
              title: const Text('Bağışladım'),
              onTap: () => Navigator.pop(context, 'bagis'),
            ),
            ListTile(
              leading: const Icon(Icons.sell_outlined),
              title: const Text('Sattım (ikinci el)'),
              onTap: () => Navigator.pop(context, 'satis'),
            ),
            ListTile(
              leading: const Icon(Icons.recycling_outlined),
              title: const Text('Geri dönüşüme verdim'),
              onTap: () => Navigator.pop(context, 'geri_donusum'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action != null) await _act(item, action);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('Elden çıkar')),
      body: _loading && data == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && data == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_outlined),
                    label: const Text('Tekrar dene'),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  _ImpactCard(data!.removed),
                  const SizedBox(height: 18),
                  if (data.candidates.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'Şu an elden çıkarmanı önereceğim bir parça yok. '
                        'Uzun süre giymediğin parçalar burada görünecek '
                        '(tüm mevsim parçalar için 6 ay, mevsimlik '
                        'parçalar için 1 yıl).',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    )
                  else ...[
                    Text(
                      'Önerilen ${data.candidates.length} parça',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    for (final c in data.candidates)
                      _CandidateCard(
                        item: c,
                        busy: _busy.contains(c.id),
                        onRemove: () => _askRemove(c),
                        onKeep: () => _act(c, 'tut'),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _ImpactCard extends StatelessWidget {
  const _ImpactCard(this.summary);
  final RemovalSummary summary;

  @override
  Widget build(BuildContext context) {
    final c = summary.counts;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.successSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: context.colors.success.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.eco_outlined, color: context.colors.success),
              const SizedBox(width: 8),
              Text(
                'Sürdürülebilir dolap',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: context.colors.success),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(summary.message, style: Theme.of(context).textTheme.bodyMedium),
          if (summary.total > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Badge('Bağış', c['bagis'] ?? 0),
                _Badge('İkinci el', c['satis'] ?? 0),
                _Badge('Geri dönüşüm', c['geri_donusum'] ?? 0),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.count);
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$label: $count',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.item,
    required this.busy,
    required this.onRemove,
    required this.onKeep,
  });

  final DeclutterCandidate item;
  final bool busy;
  final VoidCallback onRemove;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final title = [categoryLabel(item.category), ?item.colorName].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 64, height: 64, child: _Thumb(item.imagePath)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    for (final r in item.reasons)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '• $r',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (busy)
            const Center(child: CircularProgressIndicator(strokeWidth: 2))
          else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onRemove,
                    icon: const Icon(
                      Icons.volunteer_activism_outlined,
                      size: 18,
                    ),
                    label: const Text('Elden çıkar'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onKeep,
                    child: const Text('Tutuyorum'),
                  ),
                ),
                IconButton(
                  tooltip: 'Bu parçayla kombin gör',
                  icon: const Icon(Icons.auto_awesome_outlined),
                  onPressed: () => showItemOutfitsSheet(
                    context,
                    clothingId: item.id,
                    title: title,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.path);
  final String? path;

  @override
  Widget build(BuildContext context) {
    final p = path;
    if (p == null || p.isEmpty) {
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
        '${ApiClient.baseUrl}/${p.replaceAll('\\', '/').replaceFirst(RegExp('^/'), '')}',
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) =>
            Icon(Icons.broken_image_outlined, color: context.colors.onTile),
      ),
    );
  }
}
