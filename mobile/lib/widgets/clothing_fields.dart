import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/clothing_repository.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Çoklu mevsim seçimi. Boş küme "tüm mevsimler" demektir.
class SeasonChips extends StatelessWidget {
  const SeasonChips({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final all = selected.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Mevsim (birden fazla seçebilirsin)',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              label: Text(kSeasonLabels['tum']!),
              selected: all,
              onSelected: enabled ? (_) => onChanged(<String>{}) : null,
            ),
            for (final s in kSeasonOrder)
              FilterChip(
                label: Text(kSeasonLabels[s]!),
                selected: selected.contains(s),
                onSelected: enabled
                    ? (v) {
                        final next = {...selected};
                        v ? next.add(s) : next.remove(s);
                        // Dördü seçildiyse "tüm mevsimler"e döner.
                        onChanged(next.length == kSeasonOrder.length ? <String>{} : next);
                      }
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}

/// Damlalıkla seçilen renk (HSL, backend ölçeğinde: s/l 0-100).
class PickedColor {
  const PickedColor(this.color, this.name);

  final Color color;
  final String? name;

  HSLColor get hsl => HSLColor.fromColor(color);
  double get hue => hsl.hue;
  double get saturation => hsl.saturation * 100;
  double get lightness => hsl.lightness * 100;
}

/// Fotoğraftan renk seçtirir ve sunucudan Türkçe adını alır.
Future<PickedColor?> pickColorFromImage(
  BuildContext context,
  ImageProvider image,
) async {
  final color = await Navigator.of(context).push<Color>(
    MaterialPageRoute(builder: (_) => EyedropperScreen(image: image)),
  );
  if (color == null) return null;
  final hsl = HSLColor.fromColor(color);
  String? name;
  try {
    name = await ClothingRepository().colorName(
      hsl.hue,
      hsl.saturation * 100,
      hsl.lightness * 100,
    );
  } catch (_) {
    name = null;
  }
  return PickedColor(color, name);
}

/// Çizim uygulamalarındaki damlalık: fotoğrafta bir noktaya dokunulur,
/// o noktanın (çevresinin ortalaması) rengi seçilir.
class EyedropperScreen extends StatefulWidget {
  const EyedropperScreen({super.key, required this.image});

  final ImageProvider image;

  @override
  State<EyedropperScreen> createState() => _EyedropperScreenState();
}

class _EyedropperScreenState extends State<EyedropperScreen> {
  ui.Image? _image;
  ByteData? _pixels;
  Offset? _point;
  Color? _color;
  String? _error;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _stream = widget.image.resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener(
      (info, _) => _load(info.image),
      onError: (_, _) {
        if (mounted) setState(() => _error = 'Fotoğraf yüklenemedi');
      },
    );
    _stream!.addListener(_listener!);
  }

  Future<void> _load(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (!mounted) return;
    setState(() {
      _image = image;
      _pixels = data;
    });
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    super.dispose();
  }

  Rect _imageRect(Size box) {
    final img = _image!;
    final size = Size(img.width.toDouble(), img.height.toDouble());
    final fitted = applyBoxFit(BoxFit.contain, size, box);
    return Alignment.center.inscribe(fitted.destination, Offset.zero & box);
  }

  void _sample(Offset local, Size box) {
    final img = _image;
    final data = _pixels;
    if (img == null || data == null) return;
    final rect = _imageRect(box);
    if (!rect.contains(local)) return;
    final px = ((local.dx - rect.left) / rect.width * img.width).floor();
    final py = ((local.dy - rect.top) / rect.height * img.height).floor();
    // Gürültüye karşı 7x7 çevrenin ortalaması; şeffaf (arka planı silinmiş)
    // pikseller sayılmaz.
    var r = 0, g = 0, b = 0, n = 0;
    for (var dy = -3; dy <= 3; dy++) {
      for (var dx = -3; dx <= 3; dx++) {
        final x = px + dx, y = py + dy;
        if (x < 0 || y < 0 || x >= img.width || y >= img.height) continue;
        final i = (y * img.width + x) * 4;
        if (data.getUint8(i + 3) < 128) continue;
        r += data.getUint8(i);
        g += data.getUint8(i + 1);
        b += data.getUint8(i + 2);
        n++;
      }
    }
    setState(() {
      _point = local;
      _color = n == 0 ? null : Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return Scaffold(
      appBar: AppBar(title: const Text('Damlalık: rengi seç')),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Fotoğrafta kıyafetin asıl rengine dokun ya da parmağını '
              'kaydırarak doğru noktayı bul.',
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!))
                : _image == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, c) {
                          final box = Size(c.maxWidth, c.maxHeight);
                          return GestureDetector(
                            onTapDown: (d) => _sample(d.localPosition, box),
                            onPanStart: (d) => _sample(d.localPosition, box),
                            onPanUpdate: (d) => _sample(d.localPosition, box),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: RawImage(image: _image, fit: BoxFit.contain),
                                ),
                                if (_point != null)
                                  Positioned(
                                    left: _point!.dx - 22,
                                    top: _point!.dy - 22,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: color,
                                          border: Border.all(color: Colors.white, width: 3),
                                          boxShadow: const [
                                            BoxShadow(color: Colors.black45, blurRadius: 6),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color ?? Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.colors.line),
                    ),
                    child: color == null
                        ? Icon(Icons.colorize_outlined, color: context.colors.slate)
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          color == null ? null : () => Navigator.of(context).pop(color),
                      icon: const Icon(Icons.check),
                      label: const Text('Bu rengi kullan'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renk kutusu + ad alanı + damlalık düğmesi.
class ColorPickerRow extends StatelessWidget {
  const ColorPickerRow({
    super.key,
    required this.color,
    required this.nameController,
    required this.onPick,
    this.enabled = true,
  });

  final Color? color;
  final TextEditingController nameController;
  final VoidCallback? onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: color ?? context.colors.line,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.line),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: nameController,
                enabled: enabled,
                decoration: const InputDecoration(
                  labelText: 'Renk adı',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.palette_outlined),
                ),
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: enabled ? onPick : null,
            icon: const Icon(Icons.colorize_outlined, size: 20),
            label: const Text('Renk yanlış mı? Damlalıkla fotoğraftan seç'),
          ),
        ),
        if (enabled) _ColorNameQuickPick(controller: nameController),
      ],
    );
  }
}

/// Sık kullanılan renk adları ve örnek tonları: ad yanlışsa tek dokunuşla
/// düzeltilir (ör. otomatik "turuncu" yerine "krem").
const kColorNameSwatches = <String, Color>{
  'krem': Color(0xFFF3E9D2),
  'bej': Color(0xFFD9C3A3),
  'pudra': Color(0xFFE6C1B8),
  'deve tüyü': Color(0xFFC19A6B),
  'taba': Color(0xFFA0522D),
  'kahverengi': Color(0xFF6B4423),
  'haki': Color(0xFF7A7449),
  'beyaz': Color(0xFFFAFAFA),
  'gri': Color(0xFF9E9E9E),
  'siyah': Color(0xFF212121),
  'lacivert': Color(0xFF1F2A4D),
  'mavi': Color(0xFF3B6FB6),
  'yeşil': Color(0xFF3E8E4F),
  'sarı': Color(0xFFE8C547),
  'turuncu': Color(0xFFE9782B),
  'kırmızı': Color(0xFFC62E2E),
  'bordo': Color(0xFF6D1A26),
  'pembe': Color(0xFFE58FB0),
  'mor': Color(0xFF7B4BA0),
};

class _ColorNameQuickPick extends StatefulWidget {
  const _ColorNameQuickPick({required this.controller});

  final TextEditingController controller;

  @override
  State<_ColorNameQuickPick> createState() => _ColorNameQuickPickState();
}

class _ColorNameQuickPickState extends State<_ColorNameQuickPick> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _open = true),
          icon: const Icon(Icons.format_list_bulleted, size: 20),
          label: const Text('Adı listeden seç'),
        ),
      );
    }
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final current = value.text.trim().toLowerCase();
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in kColorNameSwatches.entries)
              ChoiceChip(
                avatar: CircleAvatar(
                  radius: 8,
                  backgroundColor: e.value,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: context.colors.line),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                label: Text(e.key),
                visualDensity: VisualDensity.compact,
                selected: current == e.key,
                onSelected: (_) => widget.controller.text = e.key,
              ),
          ],
        );
      },
    );
  }
}
