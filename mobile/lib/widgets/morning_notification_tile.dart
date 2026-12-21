import 'package:flutter/material.dart';
import 'package:dijital_dolap/services/morning_notifier.dart';
import 'package:dijital_dolap/theme/app_theme.dart';

/// Profil > Tercihler: sabah bildirimi aç/kapa, saat seç, şimdi dene.
class MorningNotificationTile extends StatefulWidget {
  const MorningNotificationTile({super.key});

  @override
  State<MorningNotificationTile> createState() =>
      _MorningNotificationTileState();
}

class _MorningNotificationTileState extends State<MorningNotificationTile> {
  MorningSettings? _settings;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    MorningNotifier.load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
  }

  Future<void> _apply({bool? enabled, TimeOfDay? time}) async {
    final s = _settings;
    if (s == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final on = enabled ?? s.enabled;
    final hour = time?.hour ?? s.hour;
    final minute = time?.minute ?? s.minute;
    final ok = await MorningNotifier.configure(
      enabled: on,
      hour: hour,
      minute: minute,
    );
    final next = await MorningNotifier.load();
    if (!mounted) return;
    setState(() {
      _settings = next;
      _busy = false;
    });
    if (on && !ok) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Bildirim izni verilmedi; telefon ayarlarından açabilirsin.'),
      ));
    } else if (on) {
      messenger.showSnackBar(SnackBar(
        content: Text(next.city == null
            ? 'Her sabah ${next.timeLabel} civarı öneri göndereceğim. '
                'Hava durumu için Kombinler’de bir şehir seç.'
            : 'Her sabah ${next.timeLabel} civarı ${next.city} havasına göre '
                'öneri göndereceğim.'),
      ));
    }
  }

  Future<void> _pickTime() async {
    final s = _settings;
    if (s == null) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: s.hour, minute: s.minute),
      helpText: 'Bildirim saati',
    );
    if (picked != null) await _apply(time: picked);
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (!MorningNotifier.supported) {
      return const ListTile(
        leading: Icon(Icons.notifications_none, color: AppColors.slate),
        title: Text('Sabah bildirimi'),
        subtitle: Text('Yalnızca Android uygulamasında',
            style: TextStyle(fontSize: 12)),
      );
    }
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.wb_sunny_outlined, color: AppColors.ink),
          title: const Text('Sabah bildirimi'),
          subtitle: Text(
            s == null
                ? ''
                : s.enabled
                    ? 'Her sabah ${s.timeLabel}: hava + kombin önerisi'
                    : '“Bugün 4°C, sana şu kombini önerdim”',
            style: const TextStyle(fontSize: 12),
          ),
          value: s?.enabled ?? false,
          onChanged: s == null || _busy ? null : (v) => _apply(enabled: v),
        ),
        if (s != null && s.enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text('Saat ${s.timeLabel}'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _busy ? null : MorningNotifier.showNow,
                  child: const Text('Şimdi dene'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
