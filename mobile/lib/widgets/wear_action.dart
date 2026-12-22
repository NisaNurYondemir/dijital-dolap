import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/widgets/reservation_guard.dart';
import 'package:dijital_dolap/widgets/wear_feedback_sheet.dart';

/// "Giydim": kombini bugünün kaydı olarak işler, ardından puanlama açılır.
///
/// Kombin bir etkinliğe ayrıldıysa önce sorar. Kayıt yapılmadıysa null döner.
Future<WearEntry?> wearOutfit(BuildContext context, Outfit outfit) async {
  final wear = context.read<WearProvider>();
  final ids = outfit.id != null
      ? const <int>[]
      : [for (final c in outfit.clothes) c.id];
  final allowed = await confirmWearIfReserved(
    context,
    outfitId: outfit.id,
    clothingIds: ids,
  );
  if (!allowed || !context.mounted) return null;
  final entry = outfit.id != null
      ? await wear.log(outfitId: outfit.id)
      : await wear.log(clothingIds: ids);
  if (!context.mounted) return entry;
  final messenger = ScaffoldMessenger.of(context);
  if (entry == null) {
    messenger.showSnackBar(
      SnackBar(content: Text(wear.error ?? 'Giyim kaydedilemedi')),
    );
    return null;
  }
  // Puanlama ekranı hemen açılır; bildirim sadece onay verir
  // (bildirim butonu web'de güvenilir çalışmadığı için aksiyon yok).
  messenger.showSnackBar(
    const SnackBar(content: Text('Giyildi olarak işaretlendi!')),
  );
  await showWearFeedbackSheet(context, entry);
  return entry;
}
