import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/data/settings_repository.dart';
import 'package:dijital_dolap/models/preferences.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/providers/laundry_provider.dart';
import 'package:dijital_dolap/screens/laundry_screen.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/utils/error_text.dart';
import 'package:dijital_dolap/widgets/preference_sections.dart';

const _laterNote = 'Bunların hepsini istediğin zaman Profil > Kombin '
    'tercihleri bölümünden oluşturabilir ya da değiştirebilirsin.';

/// Kayıttan sonra bir kez gösterilen tanıtım akışı: tarz, renkler,
/// tesettür, istenmeyen parçalar, ayakkabı/üşüme/tekrar, haftalık program
/// ve (istenirse) kirlenme ayarı. Her adım ve akışın tamamı atlanabilir.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Step {
  const _Step(this.title, this.build);
  final String title;
  final Widget Function(UserPreferences prefs, VoidCallback onChanged) build;
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _repo = SettingsRepository();
  final _pages = PageController();
  UserPreferences? _prefs;
  Map<String, dynamic>? _snapshot; // adım "Atla" ile geri alınsın diye
  String? _error;
  bool _saving = false;
  bool _laundryOpen = false;
  int _index = 0; // 0 = karşılama

  late final List<_Step> _steps = [
    _Step('Tarz', (p, c) => StyleSection(prefs: p, onChanged: c)),
    _Step('Renkler', (p, c) => ColorsSection(prefs: p, onChanged: c)),
    _Step('Tesettür', (p, c) => HijabSection(prefs: p, onChanged: c)),
    _Step('İstenmeyen parçalar',
        (p, c) => ExclusionsSection(prefs: p, onChanged: c)),
    _Step('Rahatlık', (p, c) => ComfortSection(prefs: p, onChanged: c)),
    _Step('Haftalık program',
        (p, c) => ScheduleSection(prefs: p, onChanged: c)),
    _Step('Kirlenme', (p, c) => _laundryStep()),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final prefs = await _repo.getPreferences();
      if (!mounted) return;
      setState(() => _prefs = prefs);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  void _changed() => setState(() {});

  void _goTo(int index) {
    _snapshot = _prefs?.toJson();
    setState(() => _index = index);
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// Bu adımda yapılan değişiklikleri geri alıp sonraki adıma geçer.
  void _skipStep() {
    final snap = _snapshot;
    final prefs = _prefs;
    if (snap != null && prefs != null) {
      final restored = UserPreferences.fromJson({
        ...snap,
        'onboarded': prefs.onboarded,
      })..options = prefs.options;
      _prefs = restored;
    }
    _next();
  }

  void _next() {
    if (_index >= _steps.length) {
      _finish();
    } else {
      _goTo(_index + 1);
    }
  }

  Future<void> _finish() async {
    final prefs = _prefs;
    if (prefs == null) return;
    setState(() => _saving = true);
    try {
      final saved = await _repo.savePreferences(prefs, completeOnboarding: true);
      if (!mounted) return;
      context.read<AuthProvider>().markOnboarded(hijab: saved.hijab);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }

  Future<void> _skipAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tarz profilini şimdilik geç'),
        content: const Text(_laterNote),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Geç'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _repo.skipOnboarding();
      if (mounted) context.read<AuthProvider>().markOnboarded();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
    }
  }

  Widget _laundryStep() {
    final laundry = context.watch<LaundryProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PrefSectionHeader(
          'Kıyafetlerin ne zaman kirlensin?',
          subtitle: 'Uygulama, bir parçayı kaç kez giydikten sonra kirli '
              'sepetine atacağını tür bazında bilir (ör. tişört 1, jean 2 '
              'giyiliş). Varsayılanlar çoğu kişiye uyar.',
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _laundryOpen,
          title: const Text('Şimdi kendim ayarlamak istiyorum',
              style: TextStyle(fontWeight: FontWeight.w600)),
          onChanged: (v) {
            setState(() => _laundryOpen = v);
            if (v && laundry.rules.isEmpty) laundry.load();
          },
        ),
        Text(
          'Bunu sonra Profil > Çamaşır bölümünden de değiştirebilirsin.',
          style: TextStyle(fontSize: 12, color: context.colors.slate),
        ),
        if (_laundryOpen) ...[
          const SizedBox(height: 12),
          if (laundry.loading && laundry.rules.isEmpty)
            const Center(child: CircularProgressIndicator())
          else
            LaundryRulesPanel(rules: laundry.rules),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // Uzun başlık ("İstenmeyen parçalar") dar ekranda kesilmesin.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_index == 0
              ? 'Hoş geldin'
              : '${_steps[_index - 1].title} · $_index/${_steps.length}'),
        ),
        actions: [
          if (prefs != null && _index > 0)
            TextButton(
              onPressed: _saving ? null : _skipAll,
              child: const Text('Tümünü geç'),
            ),
        ],
      ),
      body: prefs == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            child: const Text('Tekrar dene'),
                          ),
                          TextButton(
                            onPressed: () =>
                                context.read<AuthProvider>().markOnboarded(),
                            child: const Text('Şimdilik geç'),
                          ),
                        ],
                      ),
                    ),
            )
          : PageView(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _Welcome(
                  saving: _saving,
                  onStart: () => _goTo(1),
                  onSkip: _skipAll,
                ),
                for (final step in _steps)
                  ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [step.build(prefs, _changed)],
                  ),
              ],
            ),
      bottomNavigationBar: prefs == null || _index == 0
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => _goTo(_index - 1),
                      child: const Text('Geri'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _saving ? null : _skipStep,
                      child: const Text('Bu soruyu atla'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _next,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_index == _steps.length ? 'Bitir' : 'Devam'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.saving,
    required this.onStart,
    required this.onSkip,
  });

  final bool saving;
  final VoidCallback onStart;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      children: [
        Icon(Icons.checkroom, size: 56, color: context.colors.accent),
        const SizedBox(height: 16),
        Text(
          'Seni biraz tanıyalım',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: context.colors.ink,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Birkaç kısa soruyla tarzını, tesettür tercihini, okulda ya da '
          'işte giymek istemediğin parçaları öğrenelim. Öneriler ilk '
          'günden sana göre olsun. Her soruyu atlayabilirsin.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.colors.slate),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: saving ? null : onStart,
          child: const Text('Tarz profilimi oluştur'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: saving ? null : onSkip,
          child: const Text('Şimdilik geç'),
        ),
        const SizedBox(height: 8),
        Text(
          _laterNote,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: context.colors.slate),
        ),
      ],
    );
  }
}
