import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/data/outfit_repository.dart';
import 'package:dijital_dolap/models/outfit_extras.dart';

/// Giyilmek istenen kombin bir etkinlik için ayrıldıysa kullanıcıya sorar.
///
/// Devam edilecekse true döner. Kontrol başarısız olursa (ör. eski sunucu)
/// kullanıcı engellenmez.
Future<bool> confirmWearIfReserved(
  BuildContext context, {
  List<int> clothingIds = const [],
  int? outfitId,
}) async {
  ReservationConflict? conflict;
  try {
    conflict = await OutfitRepository().reservationCheck(
      clothingIds: clothingIds,
      outfitId: outfitId,
    );
  } catch (_) {
    return true;
  }
  if (conflict == null || !context.mounted) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.event_available_outlined),
      title: const Text('Bu kombin ayrıldı'),
      content: Text(
        'Bu kombin ${conflict!.event.message}. '
        'Yine de bugün giymek istiyor musun?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Yine de giy'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Kombin başka bir etkinliğe ayrılmışsa taşımadan önce sorar; yoksa öbür
/// etkinlik sessizce kombinsiz kalırdı. Devam edilecekse true döner.
Future<bool> confirmMoveReservation(
  BuildContext context, {
  required List<int> clothingIds,
  required int eventId,
}) async {
  final ids = clothingIds.toSet();
  final other = context
      .read<OutfitProvider>()
      .outfits
      .where((o) =>
          o.reservedEvent != null &&
          o.reservedEvent!.id != eventId &&
          setEquals({for (final c in o.clothes) c.id}, ids))
      .firstOrNull
      ?.reservedEvent;
  if (other == null) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.event_available_outlined),
      title: const Text('Bu kombin ayrıldı'),
      content: Text(
        'Bu kombin "${other.title}" için ayrılmış. Buraya taşırsan '
        '"${other.title}" kombinsiz kalır.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Buraya taşı'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// "📅 Düğün (20 Ocak) için ayrıldı" rozeti.
class ReservedBadge extends StatelessWidget {
  const ReservedBadge({super.key, required this.event});

  final ReservedEvent event;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_available_outlined, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              event.message,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.colors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ayrılma rozetini kombin görselinin köşesine koyar: rozet sonradan
/// gelince ya da kalkınca altındaki düğmeler yer değiştirmez.
class ReservedOverlay extends StatelessWidget {
  const ReservedOverlay({super.key, required this.event, required this.child});

  final ReservedEvent? event;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        if (event != null)
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.topLeft,
              child: DecoratedBox(
                // Rozetin zemini saydam; kıyafetin üstünde okunur kalsın.
                decoration: BoxDecoration(
                  color: context.colors.card,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ReservedBadge(event: event!),
              ),
            ),
          ),
      ],
    );
  }
}

/// Etkinlik seçimi: null = vazgeçildi, 0 = ayırmayı kaldır, >0 = etkinlik id.
Future<int?> pickReservationEvent(
  BuildContext context, {
  required List<({int id, String title, DateTime date})> events,
  int? currentId,
}) {
  final today = DateTime.now();
  final upcoming = events
      .where((e) => !DateTime(e.date.year, e.date.month, e.date.day)
          .isBefore(DateTime(today.year, today.month, today.day)))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text(
              'Hangi etkinlik için ayıralım?',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Ayrılan kombin önerilerde en sona alınır; giymek istediğinde '
              'sana hatırlatırım.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          if (upcoming.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Takviminde ileri tarihli etkinlik yok. Önce Takvim '
                'sekmesinden etkinlik ekle.',
              ),
            ),
          for (final e in upcoming)
            ListTile(
              leading: Icon(e.id == currentId
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off),
              title: Text(e.title),
              subtitle: Text('${e.date.day}.${e.date.month}.${e.date.year}'),
              onTap: () => Navigator.pop(ctx, e.id),
            ),
          if (currentId != null)
            ListTile(
              leading: const Icon(Icons.event_busy_outlined),
              title: const Text('Ayırmayı kaldır'),
              onTap: () => Navigator.pop(ctx, 0),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
