import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:dijital_dolap/providers/auth_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Kayıttan sonra e-postaya gelen 6 haneli kodun girildiği ekran.
/// Kod doğrulanınca oturum açılır ve ana sayfaya dönülür.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.email});

  final String email;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? context.colors.danger : null,
    ));
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      _snack('Kod 6 haneli olmalı', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    final error = await context.read<AuthProvider>().verifyEmail(widget.email, code);
    if (!mounted) return;
    if (error != null) {
      _snack(error, error: true);
      return;
    }
    // Oturum açıldı: kök ekran ana sayfaya geçti, bu sayfayı kapat.
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _resend() async {
    final error = await context.read<AuthProvider>().resendVerification(widget.email);
    if (!mounted) return;
    _snack(error ?? 'Yeni kod gönderildi', error: error != null);
  }

  @override
  Widget build(BuildContext context) {
    final loading = context.watch<AuthProvider>().loading;
    return Scaffold(
      appBar: AppBar(title: const Text('E-postanı doğrula')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.mark_email_read_outlined,
                      size: 64, color: context.colors.ink),
                  const SizedBox(height: 16),
                  Text(
                    '${widget.email} adresine 6 haneli bir kod gönderdik. '
                    'Hesabını etkinleştirmek için kodu aşağıya gir.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Mail gelmediyse spam/gereksiz klasörüne de bak.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontSize: 28,
                      letterSpacing: 10,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: const InputDecoration(
                      hintText: '••••••',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _verify(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: loading ? null : _verify,
                      child: loading
                          ? SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: context.colors.slate),
                            )
                          : const Text('Doğrula ve giriş yap'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: loading ? null : _resend,
                    child: const Text('Kodu tekrar gönder'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
