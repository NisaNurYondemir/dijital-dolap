import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/settings_repository.dart';
import 'package:dijital_dolap/utils/error_text.dart';

/// Gönüllü veri paylaşımı onayı.
///
/// İlke: kullanıcı açıkça "Kabul ediyorum" demedikçe hiçbir verisi model
/// eğitimi için kullanılmaz. Soru bir kez sorulur; karar Profil'den her an
/// değiştirilebilir, izin geri alınınca paylaşılan örnekler silinir.
const _consentBody =
    'Kıyafet türünü tanıyan modelimiz bazen yanılabiliyor (ör. gömleği '
    'trençkot sanmak). İzin verirsen, bundan sonra eklediğin kıyafetlerin '
    'arka planı silinmiş fotoğrafını ve seçtiğin türü, modeli iyileştirmek '
    'için saklarız.\n\n'
    '• Yalnızca kıyafet fotoğrafı ve türü saklanır; adın, e-postan, '
    'konumun saklanmaz.\n'
    '• Kabul etmezsen hiçbir verin bu amaçla kullanılmaz; uygulama aynen '
    'çalışır.\n'
    '• İznini Profil > Veri paylaşımı bölümünden istediğin an geri '
    'alabilirsin; geri alınca paylaştığın örnekler silinir.';

/// Onay penceresi. Kullanıcı seçim yaparsa true/false, kapatırsa null.
Future<bool?> showDataSharingDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.volunteer_activism_outlined),
      title: const Text(
          'Uygulamayı iyileştirmemize destek olmak ister misin?'),
      content: const SingleChildScrollView(child: Text(_consentBody)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Hayır, teşekkürler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Kabul ediyorum'),
        ),
      ],
    ),
  );
}

bool _askedThisSession = false;

/// Kullanıcı daha önce karar vermediyse soruyu bir kez sorar.
Future<void> askDataSharingOnce(BuildContext context) async {
  if (_askedThisSession) return;
  _askedThisSession = true;
  final repo = SettingsRepository();
  try {
    final status = await repo.getDataSharing();
    if (status.decided || !context.mounted) return;
    final answer = await showDataSharingDialog(context);
    if (answer == null) {
      _askedThisSession = false; // kapattıysa sonra yine sorulabilir
      return;
    }
    await repo.setDataSharing(answer);
  } catch (_) {
    // Eski sunucu ya da bağlantı hatası: soru sorulmaz, veri paylaşılmaz.
  }
}

/// Profil ekranındaki "Veri paylaşımı" anahtarı.
class DataSharingTile extends StatefulWidget {
  const DataSharingTile({super.key});

  @override
  State<DataSharingTile> createState() => _DataSharingTileState();
}

class _DataSharingTileState extends State<DataSharingTile> {
  final _repo = SettingsRepository();
  DataSharingStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await _repo.getDataSharing();
      if (mounted) setState(() => _status = status);
    } catch (_) {
      // Sunucu desteklemiyorsa anahtar kapalı görünür.
    }
  }

  Future<void> _toggle(bool enable) async {
    final messenger = ScaffoldMessenger.of(context);
    if (enable) {
      final ok = await showDataSharingDialog(context);
      if (ok != true) return;
    } else {
      final count = _status?.sharedCount ?? 0;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Veri paylaşımı kapatılsın mı?'),
          content: Text(count > 0
              ? 'Şimdiye kadar paylaştığın $count örnek silinecek ve '
                  'bundan sonra hiçbir veri paylaşılmayacak.'
              : 'Bundan sonra hiçbir veri paylaşılmayacak.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Kapat ve sil'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      final status = await _repo.setDataSharing(enable);
      if (!mounted) return;
      setState(() => _status = status);
      messenger.showSnackBar(SnackBar(
        content: Text(enable
            ? 'Teşekkürler! Yeni eklediğin kıyafetler modeli iyileştirmek '
                'için kullanılacak.'
            : 'Veri paylaşımı kapatıldı'
                '${status.deletedCount > 0 ? '; ${status.deletedCount} örnek silindi' : ''}.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final enabled = status?.enabled ?? false;
    return SwitchListTile(
      secondary: const Icon(Icons.volunteer_activism_outlined),
      title: const Text('Veri paylaşımı (gönüllü)'),
      subtitle: Text(
        enabled
            ? 'Açık · ${status!.sharedCount} örnek paylaşıldı'
            : 'Kapalı · verilerin model eğitiminde kullanılmaz',
      ),
      value: enabled,
      onChanged: status == null || _busy ? null : _toggle,
    );
  }
}
