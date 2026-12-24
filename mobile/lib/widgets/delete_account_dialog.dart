import 'package:flutter/material.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Şifre onaylı hesap silme penceresi. [onDelete] hata metni ya da başarıda
/// null döner. Hesap silindiyse true, vazgeçildiyse false.
Future<bool> showDeleteAccountDialog(
  BuildContext context,
  Future<String?> Function(String password) onDelete,
) async {
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeleteAccountDialog(onDelete: onDelete),
  );
  return deleted ?? false;
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.onDelete});

  final Future<String?> Function(String password) onDelete;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _error = 'Şifre gerekli');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onDelete(_password.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Hesabımı sil'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Hesabın, kıyafetlerin, kombinlerin ve bütün fotoğrafların '
                'kalıcı olarak silinir. Bu işlem geri alınamaz.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Şifren',
                  errorText: _error,
                  errorMaxLines: 3,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: _busy ? null : _submit,
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: Text(_busy ? 'Siliniyor...' : 'Kalıcı olarak sil'),
          ),
        ],
      ),
    );
  }
}
