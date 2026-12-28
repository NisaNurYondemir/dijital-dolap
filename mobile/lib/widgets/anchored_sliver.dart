import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Tamamı ekranın üstünde kalmışken boyu değişirse kaydırma konumunu aynı
/// miktarda düzelten kutu. Böylece kullanıcının baktığı içerik sıçramaz.
class AnchoredSliver extends SingleChildRenderObjectWidget {
  const AnchoredSliver({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnchoredSliver();
}

class _RenderAnchoredSliver extends RenderSliverToBoxAdapter {
  double? _lastExtent;

  @override
  void performLayout() {
    final before = _lastExtent;
    super.performLayout();
    final extent = child?.size.height ?? 0;
    _lastExtent = extent;
    if (before == null || before == extent) return;
    final offset = constraints.scrollOffset;
    if (offset > 0 && offset >= before) {
      geometry = SliverGeometry(scrollOffsetCorrection: extent - before);
    }
  }
}
