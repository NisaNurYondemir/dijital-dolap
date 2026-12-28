import 'package:flutter/material.dart';
import 'package:dijital_dolap/widgets/morning_notification_tile.dart';
import 'package:dijital_dolap/widgets/theme_mode_tile.dart';
import 'package:dijital_dolap/widgets/data_sharing.dart';
import 'package:dijital_dolap/widgets/delete_account_dialog.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/providers/clothing_provider.dart';
import 'package:dijital_dolap/providers/occasion_provider.dart';
import 'package:dijital_dolap/providers/outfit_provider.dart';
import 'package:dijital_dolap/providers/wear_provider.dart';
import 'package:dijital_dolap/screens/laundry_screen.dart';
import 'package:dijital_dolap/screens/preferences_screen.dart';
import 'package:dijital_dolap/screens/occasion_groups_screen.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Yardım ve destek için yazılabilecek adres.
const supportEmail = 'yondemirnisanur@gmail.com';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _snack(BuildContext context, String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? context.colors.danger : null,
    ));
  }

  // ---------- Profil fotoğrafı ----------

  Future<void> _editAvatar(BuildContext context, bool hasAvatar) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeriden seç'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Fotoğraf çek'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            if (hasAvatar)
              ListTile(
                leading: Icon(Icons.delete_outline,
                    color: context.colors.danger),
                title: Text('Fotoğrafı kaldır',
                    style: TextStyle(color: context.colors.danger)),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    final auth = context.read<AuthProvider>();
    String? error;
    if (choice == 'delete') {
      error = await auth.deleteAvatar();
    } else {
      final XFile? picked;
      try {
        picked = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1024,
          imageQuality: 85,
          preferredCameraDevice: CameraDevice.front,
        );
      } catch (_) {
        if (context.mounted) {
          _snack(context, 'Fotoğraf seçilemedi', error: true);
        }
        return;
      }
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      error = await auth.uploadAvatar(bytes, picked.name);
    }
    if (!context.mounted) return;
    _snack(
      context,
      error ??
          (choice == 'delete'
              ? 'Profil fotoğrafı kaldırıldı'
              : 'Profil fotoğrafı güncellendi'),
      error: error != null,
    );
  }

  // ---------- Kullanıcı adı ----------

  Future<void> _changeUsername(BuildContext context, String current) async {
    final nameCtrl = TextEditingController(text: current);
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final nameRe = RegExp(r'^[A-Za-z0-9_.\-]+$');

    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kullanıcı adını değiştir'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Yeni kullanıcı adı'),
                validator: (v) {
                  final value = (v ?? '').trim();
                  if (value.length < 3) return 'En az 3 karakter';
                  if (value.length > 30) return 'En fazla 30 karakter';
                  if (!nameRe.hasMatch(value)) {
                    return 'Harf, rakam, nokta, alt çizgi ve tire';
                  }
                  if (value == current) return 'Mevcut adla aynı';
                  return null;
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Şifren',
                  helperText: 'Güvenlik için şifreni onayla',
                ),
                validator: (v) =>
                    (v ?? '').isEmpty ? 'Şifre gerekli' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final error = await ctx.read<AuthProvider>().changeUsername(
                    newUsername: nameCtrl.text.trim(),
                    password: passCtrl.text,
                  );
              if (!ctx.mounted) return;
              if (error != null) {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                  content: Text(error),
                  backgroundColor: context.colors.danger,
                ));
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    passCtrl.dispose();
    if (done == true && context.mounted) {
      _snack(context, 'Kullanıcı adın güncellendi');
    }
  }

  // ---------- Yardım ve destek ----------

  Future<void> _help(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.support_agent, size: 40, color: context.colors.ink),
        title: const Text('Yardım ve destek'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Bir sorun mu yaşadın ya da önerin mi var? Bize e-posta ile '
              'yazabilirsin, en kısa sürede dönüş yaparız.',
            ),
            const SizedBox(height: 12),
            SelectableText(
              supportEmail,
              style: Theme.of(ctx)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: supportEmail));
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _snack(context, 'E-posta adresi kopyalandı');
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Kopyala'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final uri = Uri(
                scheme: 'mailto',
                path: supportEmail,
                query: 'subject=${Uri.encodeComponent('Dijital Dolap destek')}',
              );
              final ok = await launchUrl(uri);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (!ok) {
                _snack(context,
                    'Mail uygulaması açılamadı; adresi kopyalayabilirsin',
                    error: true);
              }
            },
            icon: const Icon(Icons.mail_outline, size: 18),
            label: const Text('Mail yaz'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Çıkış yap'),
        content: const Text('Hesabından çıkmak istediğine emin misin?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Çıkış yap'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      // Önce önceki hesabın verisini temizle, sonra oturumu kapat
      context.read<ClothingProvider>().clear();
      context.read<OutfitProvider>().clear();
      context.read<WearProvider>().clear();
      context.read<OccasionProvider>().clear();
      await context.read<AuthProvider>().logout();
    }
  }

  Future<void> _logoutAllDevices(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tüm cihazlardan çıkış'),
        content: const Text(
          'Hesabının açık olduğu bütün telefon ve tabletlerden, bu cihaz '
          'dahil, çıkış yapılır. Telefonunu kaybettiysen ya da başka bir '
          'cihazda açık unuttuysan bunu kullan. Devam edilsin mi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Hepsinden çık'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    // Sağlayıcıları şimdiden al: çıkıştan sonra bu ekran kapanır.
    final clothing = context.read<ClothingProvider>();
    final outfits = context.read<OutfitProvider>();
    final wear = context.read<WearProvider>();
    final occasions = context.read<OccasionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<AuthProvider>().logoutAllDevices();
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    clothing.clear();
    outfits.clear();
    wear.clear();
    occasions.clear();
  }

  Future<void> _deleteAccount(BuildContext context) async {
    // Sağlayıcıları şimdiden al: hesap silinince bu ekran kapanır.
    final auth = context.read<AuthProvider>();
    final clothing = context.read<ClothingProvider>();
    final outfits = context.read<OutfitProvider>();
    final wear = context.read<WearProvider>();
    final occasions = context.read<OccasionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await showDeleteAccountDialog(context, auth.deleteAccount);
    if (!deleted) return;
    clothing.clear();
    outfits.clear();
    wear.clear();
    occasions.clear();
    messenger.showSnackBar(
      const SnackBar(content: Text('Hesabın ve fotoğrafların silindi')),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
  final currentCtrl = TextEditingController();
  final newCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();

  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Şifre değiştir'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: currentCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Mevcut şifre'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: newCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Yeni şifre'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: confirmCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Yeni şifre tekrar'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Vazgeç'),
        ),
        TextButton(
          onPressed: () async {
            if (newCtrl.text != confirmCtrl.text) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Yeni şifreler eşleşmiyor')),
              );
              return;
            }
            if (newCtrl.text.length < 6) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Yeni şifre en az 6 karakter olmalı')),
              );
              return;
            }
            final error = await ctx.read<AuthProvider>().changePassword(
                  currentPassword: currentCtrl.text,
                  newPassword: newCtrl.text,
                );
            if (!ctx.mounted) return;
            Navigator.pop(ctx);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(error ?? 'Şifre başarıyla değiştirildi'),
                backgroundColor: error != null ? context.colors.danger : context.colors.success,
              ),
            );
          },
          child: const Text('Kaydet'),
        ),
      ],
    ),
  );
}

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final items = context.watch<ClothingProvider>().items;

    final username = (user?['username'] ?? '').toString().trim();
    final email = (user?['email'] ?? '').toString().trim();
    final displayName = username.isNotEmpty
        ? username
        : (email.isNotEmpty ? email.split('@').first : 'Kullanıcı');
    final initial = displayName.characters.first.toUpperCase();
    final avatarPath = (user?['avatar_url'] ?? '').toString();
    final avatarUrl = avatarPath.isEmpty
        ? null
        : '${ApiClient.baseUrl}/${avatarPath.replaceFirst(RegExp('^/'), '')}';

    final total = items.length;
    final dirty = items.where((i) => i.isDirty).length;
    final ironing = items.where((i) => i.needsIroning && !i.isIroned).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Kullanıcı kartı
          _Panel(
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => _editAvatar(context, avatarUrl != null),
                  child: Stack(
                    children: [
                      CircleAvatar(
                        radius: 32,
                        backgroundColor: context.colors.primary,
                        foregroundImage:
                            avatarUrl == null ? null : NetworkImage(avatarUrl),
                        child: Text(
                          initial,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: context.colors.onPrimary,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: context.colors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: context.colors.card, width: 2),
                          ),
                          child: Icon(Icons.photo_camera,
                              size: 12, color: context.colors.onPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontSize: 18),
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // İstatistikler (gerçek veri)
          Row(
            children: [
              Expanded(child: _Stat(value: '$total', label: 'Parça')),
              const SizedBox(width: 12),
              Expanded(child: _Stat(value: '$dirty', label: 'Kirli')),
              const SizedBox(width: 12),
              Expanded(child: _Stat(value: '$ironing', label: 'Ütü bekleyen')),
            ],
          ),
          const SizedBox(height: 24),

          const _SectionTitle('Tercihler'),
          _Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _NavTile(
                  icon: Icons.style_outlined,
                  title: 'Kombin tercihleri',
                  subtitle: user?['hijab'] == true
                      ? 'Tarz, tesettür (açık), istenmeyen parçalar'
                      : 'Tarz, tesettür, istenmeyen parçalar',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PreferencesScreen(),
                    ),
                  ),
                ),
                Divider(height: 1, color: context.colors.line),
                const ThemeModeTile(),
                Divider(height: 1, color: context.colors.line),
                const MorningNotificationTile(),
                Divider(height: 1, color: context.colors.line),
                _NavTile(
                  icon: Icons.local_laundry_service_outlined,
                  title: 'Çamaşır',
                  subtitle: '$dirty parça kirli',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const LaundryScreen(),
                    ),
                  ),
                ),
                Divider(height: 1, color: context.colors.line),
                _NavTile(
                  icon: Icons.local_offer_outlined,
                  title: 'Amaç grupları',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OccasionGroupsScreen(),
                    ),
                  ),
                ),
                Divider(height: 1, color: context.colors.line),
                const DataSharingTile(),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const _SectionTitle('Hesap'),
          _Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _NavTile(
                  icon: Icons.photo_camera_outlined,
                  title: 'Profil fotoğrafı',
                  onTap: () => _editAvatar(context, avatarUrl != null),
                ),
                Divider(height: 1, color: context.colors.line),
                _NavTile(
                  icon: Icons.badge_outlined,
                  title: 'Kullanıcı adını değiştir',
                  subtitle: username.isEmpty ? null : username,
                  onTap: () => _changeUsername(context, username),
                ),
                Divider(height: 1, color: context.colors.line),
                _NavTile(
                  icon: Icons.lock_outline,
                  title: 'Şifre değiştir',
                  onTap: () => _changePassword(context),
                  ),
                Divider(height: 1, color: context.colors.line),
                _NavTile(
                  icon: Icons.help_outline,
                  title: 'Yardım ve destek',
                  subtitle: supportEmail,
                  onTap: () => _help(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          OutlinedButton.icon(
            onPressed: () => _logout(context),
            icon: const Icon(Icons.logout),
            label: const Text('Çıkış yap'),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.colors.danger,
              side: BorderSide(color: context.colors.danger),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => _logoutAllDevices(context),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Tüm cihazlardan çıkış yap'),
          ),
          TextButton(
            onPressed: () => _deleteAccount(context),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Hesabımı sil'),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      // Şeffaf Material: ListTile'ın dokunma efekti ve arka plan uyarısı için
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: context.colors.ink,
            ),
          ),
          const SizedBox(height: 2),
          // Büyük yazıda "Ütü bekleyen" kesilmek yerine biraz küçülür.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: context.colors.slate,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: context.colors.ink),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: const TextStyle(fontSize: 12)),
      trailing: Icon(Icons.chevron_right, color: context.colors.slate),
    );
  }
}