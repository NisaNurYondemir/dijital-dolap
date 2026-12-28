import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/widgets/clothing_thumb.dart';
import 'package:dijital_dolap/widgets/occasion_group_dialog.dart';
import 'package:dijital_dolap/widgets/wardrobe_picker_sheet.dart';
import 'package:dijital_dolap/widgets/wear_photo.dart';

/// Giyim kaydından sonra isteğe bağlı puan + amaç sorar; kombinin giyilmiş
/// hâlinin fotoğrafını eklemek isteyip istemediğini ve öneriye kendi
/// eklediği parça (ör. atkı) olup olmadığını da sorar.
/// "Atla" denirse kayıt olduğu gibi kalır; sonradan geçmişten düzenlenebilir.

/// 5 seviyeli sıcaklık hissi: soldan sağa üşüme → ideal → sıcaklama.
const _comfortLevels = [
  (value: -2, emoji: '🥶', label: 'Çok üşüdüm'),
  (value: -1, emoji: '❄️', label: 'Biraz üşüdüm'),
  (value: 0, emoji: '👌', label: 'Tam ayarında'),
  (value: 1, emoji: '☀️', label: 'Biraz sıcakladım'),
  (value: 2, emoji: '🥵', label: 'Çok sıcakladım'),
];

Future<void> showWearFeedbackSheet(
  BuildContext context,
  WearEntry entry,
) async {
  final wear = context.read<WearProvider>();
  final occasions = context.read<OccasionProvider>();
  if (occasions.groups.isEmpty) {
    await occasions.load();
  }
  if (!context.mounted) return;

  var rating = entry.rating ?? 0;
  PickedWearPhoto? photo;
  final extras = <ClothingItem>[];
  final existingPhotoUrl = entry.photoUrlFor(ApiClient.baseUrl);
  int? comfort = entry.comfort;
  int? selectedGroupId = entry.occasionGroupId;
  if (selectedGroupId == null && entry.occasion != null) {
    final name = entry.occasion!.toLowerCase();
    for (final group in occasions.groups) {
      if (group.name.toLowerCase() == name) {
        selectedGroupId = group.id;
        break;
      }
    }
  }

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final groups = occasions.groups;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.colors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Bugün nasıldı?',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: context.colors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'İstersen puan ver, istersen atla. Sonradan da puanlayabilirsin.',
                  style: TextStyle(fontSize: 13, color: context.colors.slate),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      IconButton(
                        onPressed: () => setSheet(() => rating = i),
                        iconSize: 34,
                        icon: Icon(
                          i <= rating
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          color: i <= rating
                              ? context.colors.accent
                              : context.colors.slate,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Sıcaklık hissi',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.colors.slate,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Sol: üşüdüm · Orta: tam ayarında · Sağ: sıcakladım',
                  style: TextStyle(fontSize: 12, color: context.colors.slate),
                ),
                const SizedBox(height: 8),
                // Tek ve iki satırlık etiketlerde kutular aynı boyda kalır.
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, level) in _comfortLevels.indexed)
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setSheet(() =>
                                comfort = comfort == level.value
                                    ? null
                                    : level.value),
                            child: Container(
                              margin: EdgeInsets.symmetric(
                                horizontal: index == 0 || index == 4 ? 0 : 3,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: comfort == level.value
                                    ? context.colors.accent.withValues(alpha: 0.16)
                                    : context.colors.background,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: comfort == level.value
                                      ? context.colors.accent
                                      : Colors.transparent,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(level.emoji,
                                      style: const TextStyle(fontSize: 18)),
                                  Text(
                                    level.label,
                                    textAlign: TextAlign.center,
                                    // Büyük yazıda "sıcakladım" bölünmesin.
                                    textScaler: MediaQuery.textScalerOf(context)
                                        .clamp(maxScaleFactor: 1.1),
                                    style: TextStyle(
                                      fontSize: 9,
                                      color: comfort == level.value
                                          ? context.colors.ink
                                          : context.colors.slate,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Amaç / ortam',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.colors.slate,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final group in groups)
                      ChoiceChip(
                        label: Text(group.label),
                        selected: selectedGroupId == group.id,
                        onSelected: (_) => setSheet(
                          () => selectedGroupId = group.id,
                        ),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: const Text('Yeni grup'),
                      onPressed: () async {
                        final created = await showOccasionGroupDialog(ctx);
                        if (created != null) {
                          setSheet(() => selectedGroupId = created.id);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Kombinin fotoğrafı',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.colors.slate,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Giydiğin hâliyle fotoğrafını eklemek ister misin? '
                  'Parçalar bir aradayken nasıl durduğunu sonra da görürsün.',
                  style: TextStyle(fontSize: 12, color: context.colors.slate),
                ),
                const SizedBox(height: 8),
                _PhotoPreview(
                  photo: photo,
                  existingUrl: existingPhotoUrl,
                  onPick: () async {
                    final picked = await pickWearPhoto(ctx);
                    if (picked != null && picked.bytes.isNotEmpty) {
                      setSheet(() => photo = picked);
                    }
                  },
                  onClear: () => setSheet(() => photo = null),
                ),
                const SizedBox(height: 12),
                Text(
                  'Kombine eklediğin parça var mı?',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.colors.slate,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Örneğin önerilen kombine bir atkı eklediysen dolabından seç.',
                  style: TextStyle(fontSize: 12, color: context.colors.slate),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final item in extras)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ClothingThumb(item: item, width: 52, height: 62),
                          Positioned(
                            top: -6,
                            right: -6,
                            child: GestureDetector(
                              onTap: () =>
                                  setSheet(() => extras.remove(item)),
                              child: CircleAvatar(
                                radius: 10,
                                backgroundColor: context.colors.primary,
                                child: Icon(Icons.close,
                                    size: 12, color: context.colors.onPrimary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ActionChip(
                      key: const Key('wear-add-extra'),
                      avatar: const Icon(Icons.add, size: 16),
                      label: const Text('Dolaptan ekle'),
                      onPressed: () async {
                        final picked = await showWardrobePickerSheet(
                          ctx,
                          current: [...entry.clothes, ...extras],
                        );
                        if (picked != null && picked.isNotEmpty) {
                          setSheet(() => extras.addAll(picked));
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Atla'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: context.colors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text('Kaydet'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          );
        },
      );
    },
  );

  if (saved == true) {
    final newRating = rating > 0 ? rating : null;
    if (newRating != entry.rating ||
        comfort != entry.comfort ||
        selectedGroupId != entry.occasionGroupId) {
      await wear.updateEntry(
        entry,
        rating: newRating,
        comfort: comfort,
        occasionGroupId: selectedGroupId,
      );
    }
    final failures = <String>[];
    if (extras.isNotEmpty) {
      final ok = await wear.addItems(
        entry.id,
        [for (final c in extras) c.id],
      );
      if (ok == null) failures.add('eklenen parçalar');
    }
    final picked = photo;
    if (picked != null) {
      final ok = await wear.uploadPhoto(entry.id, picked.bytes, picked.name);
      if (ok == null) failures.add('fotoğraf');
    }
    if (failures.isNotEmpty && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          '${failures.join(' ve ')} kaydedilemedi. '
          'Geçmişten kombine dokunup tekrar ekleyebilirsin.',
        ),
      ));
    }
  }
}

/// Seçilen (veya kayıtlı) kombin fotoğrafının önizlemesi.
class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({
    required this.photo,
    required this.existingUrl,
    required this.onPick,
    required this.onClear,
  });

  final PickedWearPhoto? photo;
  final String? existingUrl;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final picked = photo;
    final Widget? image = picked != null
        ? Image.memory(Uint8List.fromList(picked.bytes), fit: BoxFit.cover)
        : existingUrl != null
            ? Image.network(existingUrl!, fit: BoxFit.cover)
            : null;
    if (image == null) {
      return OutlinedButton.icon(
        key: const Key('wear-add-photo'),
        onPressed: onPick,
        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
        label: const Text('Fotoğraf ekle'),
      );
    }
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(width: 72, height: 96, child: image),
        ),
        const SizedBox(width: 12),
        TextButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Değiştir'),
        ),
        if (picked != null)
          TextButton(onPressed: onClear, child: const Text('Vazgeç')),
      ],
    );
  }
}
