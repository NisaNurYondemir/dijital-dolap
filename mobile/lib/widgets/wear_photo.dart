import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Giyilen kombinin fotoğrafı için seçilen dosya (bayt + ad).
class PickedWearPhoto {
  const PickedWearPhoto(this.bytes, this.name);

  final List<int> bytes;
  final String name;
}

/// Kamera / galeri seçtirip kombin fotoğrafını döner. [canDelete] verilirse
/// "Fotoğrafı kaldır" da sunulur; seçilirse [PickedWearPhoto.bytes] boş döner.
Future<PickedWearPhoto?> pickWearPhoto(
  BuildContext context, {
  bool canDelete = false,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Fotoğraf çek'),
            onTap: () => Navigator.pop(ctx, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Galeriden seç'),
            onTap: () => Navigator.pop(ctx, 'gallery'),
          ),
          if (canDelete)
            ListTile(
              leading:
                  Icon(Icons.delete_outline, color: context.colors.danger),
              title: Text('Fotoğrafı kaldır',
                  style: TextStyle(color: context.colors.danger)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
        ],
      ),
    ),
  );
  if (choice == null) return null;
  if (choice == 'delete') return const PickedWearPhoto([], '');
  try {
    final picked = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (picked == null) return null;
    return PickedWearPhoto(await picked.readAsBytes(), picked.name);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fotoğraf seçilemedi')),
      );
    }
    return null;
  }
}

/// Kombin fotoğrafını tam ekranda, yakınlaştırılabilir gösterir.
void openWearPhoto(BuildContext context, String url) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Kombinin giyilmiş hâli'),
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 4,
          child: Image.network(url, fit: BoxFit.contain),
        ),
      ),
    ),
  ));
}

/// Fotoğraf yokken gösterilen "kombinin fotoğrafını ekle" kutusu.
class AddWearPhotoBox extends StatelessWidget {
  const AddWearPhotoBox({super.key, required this.onTap, this.busy = false});

  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: busy ? null : onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.accent.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              busy
                  ? const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.add_a_photo_outlined,
                      size: 28, color: context.colors.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kombinin fotoğrafını ekle',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: context.colors.ink,
                        )),
                    SizedBox(height: 2),
                    Text(
                      'Parçalar bir aradayken nasıl durduğunu sonra da gör.',
                      style: TextStyle(fontSize: 12, color: context.colors.slate),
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
