import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/settings_repository.dart';
import 'package:dijital_dolap/models/preferences.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/preference_sections.dart';

/// Profil > Kombin tercihleri: tanıtım akışındaki her şey (tarz, renkler,
/// tesettür, istenmeyen parçalar, rahatlık, haftalık program) tek ekranda.
/// Değiştirmek giyim geçmişini ya da öğrenilen tarzı silmez.
class PreferencesScreen extends StatefulWidget {
  const PreferencesScreen({super.key});

  @override
  State<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends State<PreferencesScreen> {
  final _repo = SettingsRepository();
  UserPreferences? _prefs;
  String? _error;
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final prefs = await _repo.getPreferences();
      if (mounted) setState(() => _prefs = prefs);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _changed() => setState(() => _dirty = true);

  Future<void> _save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    setState(() => _saving = true);
    try {
      final saved = await _repo.savePreferences(prefs, completeOnboarding: true);
      if (!mounted) return;
      context.read<AuthProvider>().markOnboarded(hijab: saved.hijab);
      setState(() {
        _prefs = saved;
        _dirty = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Tercihlerin kaydedildi; öneriler buna göre güncellenecek'),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    final sections = prefs == null
        ? const <Widget>[]
        : <Widget>[
            StyleSection(prefs: prefs, onChanged: _changed),
            ColorsSection(prefs: prefs, onChanged: _changed),
            HijabSection(prefs: prefs, onChanged: _changed),
            ExclusionsSection(prefs: prefs, onChanged: _changed),
            ComfortSection(prefs: prefs, onChanged: _changed),
            ScheduleSection(prefs: prefs, onChanged: _changed),
          ];
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Kaydedilmemiş değişiklikler'),
            content: const Text('Çıkarsan değişikliklerin kaybolacak.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Kal'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Çık'),
              ),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Kombin tercihleri')),
        body: prefs == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Tekrar dene'),
                          ),
                        ],
                      ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  Text(
                    'Tesettür, istenmeyen parça, renk ve desen seçimleri '
                    'hemen uygulanır. Tarz, palet ve rahatlık tercihleri ise '
                    'giydiklerinden öğrenilenle birlikte değerlendirilir; '
                    'giyim geçmişin silinmez.',
                    style: TextStyle(fontSize: 13, color: context.colors.slate),
                  ),
                  const SizedBox(height: 16),
                  for (final s in sections) ...[
                    _Card(child: s),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
        bottomNavigationBar: prefs == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton(
                    onPressed: _dirty && !_saving ? _save : null,
                    child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
                  ),
                ),
              ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
