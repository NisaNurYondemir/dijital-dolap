import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:dijital_dolap/providers/theme_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Profildeki görünüm seçimi: telefona uy, açık ya da koyu.
class ThemeModeTile extends StatelessWidget {
  const ThemeModeTile({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dark_mode_outlined, color: context.colors.ink),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Görünüm',
                  style: TextStyle(fontSize: 16, color: context.colors.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Telefon')),
                ButtonSegment(value: ThemeMode.light, label: Text('Açık')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Koyu')),
              ],
              selected: {theme.mode},
              onSelectionChanged: (s) =>
                  context.read<ThemeProvider>().setMode(s.first),
            ),
          ),
          if (theme.mode == ThemeMode.system) ...[
            const SizedBox(height: 8),
            Text(
              'Telefonun koyu moda geçince uygulama da koyulaşır.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
