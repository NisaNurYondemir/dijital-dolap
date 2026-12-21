import 'package:flutter/widgets.dart';

/// Sistem yazı tipleri değişince (ör. web'de emoji yazı tipi sonradan
/// yüklenince) altındaki ağacı baştan kurar.
///
/// Web'de emojili çipler ilk çizimde emoji yazı tipi henüz inmeden
/// ölçülüyor; yazı tipi gelince metin büyüyor ama çipin genişliği eski
/// kalıyor ve ad kesiliyordu ("🎓 Ok"). Anahtar değişince çipler yeni
/// yazı tipiyle yeniden ölçülür.
class RebuildOnFontChange extends StatefulWidget {
  const RebuildOnFontChange({super.key, required this.child});

  final Widget child;

  @override
  State<RebuildOnFontChange> createState() => _RebuildOnFontChangeState();
}

class _RebuildOnFontChangeState extends State<RebuildOnFontChange> {
  int _generation = 0;

  void _onFontsChanged() {
    if (mounted) setState(() => _generation++);
  }

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_onFontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_onFontsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_generation), child: widget.child);
}
