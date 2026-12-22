import 'package:flutter/material.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Silmeden önce kullanıcıya onay sorar. Onaylanırsa true döner.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Vazgeç'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: context.colors.danger),
          child: const Text('Sil'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
