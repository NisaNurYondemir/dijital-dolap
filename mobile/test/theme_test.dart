import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/providers/theme_provider.dart';
import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/theme/app_theme.dart';
import 'package:dijital_dolap/widgets/category_filter.dart';
import 'package:dijital_dolap/widgets/clothing_fields.dart';
import 'package:dijital_dolap/widgets/outfit_board.dart';
import 'package:dijital_dolap/widgets/theme_mode_tile.dart';
import 'package:dijital_dolap/widgets/week_strip.dart';

/// WCAG kontrast oranı (1–21). Küçük yazı için en az 4.5 istenir.
double contrast(Color text, Color surface) {
  final a = Color.alphaBlend(text, surface).computeLuminance();
  final b = surface.computeLuminance();
  final hi = a > b ? a : b, lo = a > b ? b : a;
  return (hi + 0.05) / (lo + 0.05);
}

ClothingItem _item(int id, String category) => ClothingItem.fromJson({
  'id': id,
  'user_id': 1,
  'category': category,
  'season': 'tum',
  'is_dirty': false,
  'needs_ironing': false,
  'is_ironed': true,
  'created_at': '2026-12-01T10:00:00',
});

/// [text] yazısının ekrandaki gerçek rengi ve onu taşıyan çipin zemini.
(Color, Color) _chipColors(WidgetTester tester, String text) {
  final label = find.text(text);
  final style = tester
      .renderObject<RenderParagraph>(
        find.descendant(of: label, matching: find.byType(RichText)).first,
      )
      .text
      .style!;
  final ink = tester.widget<Ink>(
    find.ancestor(of: label, matching: find.byType(Ink)).first,
  );
  final fill = (ink.decoration! as ShapeDecoration).color!;
  return (style.color!, fill);
}

void main() {
  final themes = {'açık': AppTheme.light, 'koyu': AppTheme.dark};
  final palettes = {'açık': AppPalette.light, 'koyu': AppPalette.dark};

  for (final MapEntry(key: name, value: p) in palettes.entries) {
    test('$name temada yazı ve zemin çiftleri okunur', () {
      final pairs = <String, (Color, Color)>{
        'metin/kart': (p.ink, p.card),
        'metin/zemin': (p.ink, p.background),
        'metin/gezinme': (p.ink, p.nav),
        'ikincil/kart': (p.slate, p.card),
        'düğme': (p.onPrimary, p.primary),
        'hata bildirimi': (p.onPrimary, p.danger),
        'fotoğraf zemini': (p.onTile, p.tile),
        'plan başı': (p.onPlan, p.planStart),
        'plan sonu': (p.onPlan, p.planEnd),
        'öne çıkan kart': (Colors.white, p.heroStart),
        'başarı/kart': (p.success, p.card),
        'başarı/yüzey': (p.success, p.successSurface),
        'uyarı/kart': (p.warning, p.card),
        'uyarı/yüzey': (p.warning, p.warningSurface),
        'hata/kart': (p.danger, p.card),
        'hata/yüzey': (p.danger, p.dangerSurface),
      };
      for (final e in pairs.entries) {
        expect(
          contrast(e.value.$1, e.value.$2),
          greaterThanOrEqualTo(4.5),
          reason: '$name: ${e.key}',
        );
      }
      // Siyah parçalar koyu temada da fotoğraf zemininde seçilir.
      expect(contrast(const Color(0xFF151515), p.tile), greaterThan(7));
    });
  }

  for (final MapEntry(key: name, value: theme) in themes.entries) {
    testWidgets('$name temada seçili mevsim ve kategori yazısı kaybolmaz', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                SeasonChips(selected: const {'kis'}, onChanged: (_) {}),
                CategoryFilter(
                  categories: const ['kazak', 'gomlek', 'jean'],
                  value: const CategoryFilterValue(main: 'ust', sub: 'kazak'),
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Kış', // seçili
        'Yaz',
        'Üst giyim', // seçili
        'Alt giyim',
        'Kazak (1)', // seçili
        'Gömlek (1)',
      ]) {
        final (text, fill) = _chipColors(tester, label);
        expect(contrast(text, fill), greaterThanOrEqualTo(4.5), reason: label);
      }
      expect(
        _chipColors(tester, 'Kış').$2,
        isNot(_chipColors(tester, 'Yaz').$2),
      );
    });
  }

  testWidgets('Görünüm telefona uyar, uygulamadan değişir ve hatırlanır', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    expect(await ThemeProvider.loadMode(), ThemeMode.system);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final provider = ThemeProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: Consumer<ThemeProvider>(
          builder: (_, t, _) => MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: t.mode,
            home: const Scaffold(body: ThemeModeTile()),
          ),
        ),
      ),
    );
    AppPalette colors() => tester.element(find.byType(ThemeModeTile)).colors;
    expect(colors().card, AppPalette.dark.card);

    await tester.tap(find.text('Açık'));
    await tester.pumpAndSettle();
    expect(colors().card, AppPalette.light.card);
    expect(await ThemeProvider.loadMode(), ThemeMode.light);

    await tester.tap(find.text('Koyu'));
    await tester.pumpAndSettle();
    expect(colors().card, AppPalette.dark.card);
    expect(await ThemeProvider.loadMode(), ThemeMode.dark);
  });

  test('Kombin panosu hiçbir parçayı gizlemez ve üst üste bindirmez', () {
    const size = Size(320, 240);
    for (final cats in [
      ['kazak', 'jean', 'bot', 'kaban'],
      ['elbise', 'topuklu', 'canta'],
      ['gomlek', 'kazak', 'jean', 'mont', 'bot', 'atki', 'bere', 'canta'],
      ['corap', 'bilinmeyen'],
      ['kaban'],
      ['bluz', 'pantolon', 'cizme'],
    ]) {
      final items = [for (final (i, c) in cats.indexed) _item(i + 1, c)];
      final placed = OutfitBoard.layout(items, size);
      expect(
        {for (final (i, _) in placed) i.id},
        {for (final i in items) i.id},
      );
      final board = (Offset.zero & size).inflate(0.01);
      for (final (_, r) in placed) {
        expect(r.shortestSide, greaterThan(20), reason: '$cats');
        expect(
          board.contains(r.topLeft) && board.contains(r.bottomRight),
          true,
        );
      }
      for (var a = 0; a < placed.length; a++) {
        for (var b = a + 1; b < placed.length; b++) {
          expect(
            placed[a].$2.deflate(0.01).overlaps(placed[b].$2),
            isFalse,
            reason: '$cats',
          );
        }
      }
    }
  });

  testWidgets('Hafta şeridi günü seçer, ok bütün ayı açıp kapatır', (
    tester,
  ) async {
    final picked = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeekStrip(
              selected: DateTime(2026, 12, 23),
              onDaySelected: picked.add,
            ),
          ),
        ),
      ),
    );
    // 23 Aralık 2026 çarşamba: hafta 21–27.
    expect(find.text('21'), findsOneWidget);
    expect(find.text('27'), findsOneWidget);
    expect(find.text('20'), findsNothing);
    await tester.tap(find.text('25'));
    expect(picked, [DateTime(2026, 12, 25)]);

    await tester.tap(find.byTooltip('Bütün ayı göster'));
    await tester.pumpAndSettle();
    expect(find.text('Aralık 2026'), findsOneWidget);
    await tester.tap(find.byTooltip('Haftaya dön'));
    await tester.pumpAndSettle();
    expect(find.text('Aralık 2026'), findsNothing);
  });
}
