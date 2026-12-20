import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/settings_repository.dart';
import 'package:dijital_dolap/utils/error_text.dart';

/// Profil ekranındaki "Tesettür" anahtarı. Açıkken günlük ve haftalık
/// öneriler her kombine dolaptaki şallardan renk uyumu en iyi olanı ekler.
class TesetturTile extends StatefulWidget {
  const TesetturTile({super.key});

  @override
  State<TesetturTile> createState() => _TesetturTileState();
}

class _TesetturTileState extends State<TesetturTile> {
  final _repo = SettingsRepository();
  bool _enabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await _repo.getTesettur();
      if (mounted) setState(() => _enabled = enabled);
    } catch (_) {
      // Eski sunucu: anahtar kapalı görünür.
    }
  }

  Future<void> _toggle(bool enable) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final enabled = await _repo.setTesettur(enable);
      if (!mounted) return;
      setState(() => _enabled = enabled);
      messenger.showSnackBar(SnackBar(
        content: Text(enabled
            ? 'Kombin önerilerine artık uyumlu bir şal eklenecek.'
            : 'Kombin önerilerine şal eklenmeyecek.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.face_retouching_natural_outlined),
      title: const Text('Tesettür'),
      subtitle: const Text('Her kombine dolabındaki şallardan uyumlu olanı ekle'),
      value: _enabled,
      onChanged: _busy ? null : _toggle,
    );
  }
}
