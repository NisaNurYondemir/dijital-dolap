import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:dijital_dolap/theme/app_palette.dart';
import 'package:dijital_dolap/theme/wood_background.dart';

/// Yazı tipleri: başlıklar Fraunces, diğer her şey DM Sans.
class AppFonts {
  static const heading = 'Fraunces';
  static const body = 'DM Sans';
}

class AppTheme {
  static final ThemeData light = _build(AppPalette.light, Brightness.light);
  static final ThemeData dark = _build(AppPalette.dark, Brightness.dark);

  static ThemeData _build(AppPalette p, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final indicator = p.accent.withValues(alpha: isDark ? 0.30 : 0.24);
    // Seçili sekme/çip zemini: şeffaf değil, altındaki yüzeyle karışmış hâli.
    final selectedTint = Color.alphaBlend(
      p.accent.withValues(alpha: isDark ? 0.28 : 0.20),
      p.card,
    );
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppPalette.light.primary,
          brightness: brightness,
        ).copyWith(
          primary: p.primary,
          onPrimary: p.onPrimary,
          secondary: p.accent,
          onSecondary: p.onPrimary,
          primaryContainer: selectedTint,
          onPrimaryContainer: p.ink,
          secondaryContainer: selectedTint,
          onSecondaryContainer: p.ink,
          surface: p.card,
          onSurface: p.ink,
          onSurfaceVariant: p.slate,
          surfaceContainerLowest: p.card,
          surfaceContainerLow: p.card,
          surfaceContainer: p.card,
          surfaceContainerHigh: p.card,
          surfaceContainerHighest: p.line,
          outline: p.slate,
          outlineVariant: p.line,
          error: p.danger,
          onError: p.onPrimary,
          errorContainer: p.dangerSurface,
          onErrorContainer: p.danger,
        );

    final headingStyle = TextStyle(
      fontFamily: AppFonts.heading,
      fontWeight: FontWeight.w700,
      color: p.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: AppFonts.body,
      extensions: [p],
      colorScheme: scheme,
      // Sayfa zemini şeffaf: her sayfanın arkasına ahşap dokulu zemini sayfa
      // geçişi koyar (bkz. WoodPageTransitionsBuilder).
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: p.card,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: WoodPageTransitionsBuilder(),
          TargetPlatform.iOS: WoodPageTransitionsBuilder(),
          TargetPlatform.linux: WoodPageTransitionsBuilder(),
          TargetPlatform.macOS: WoodPageTransitionsBuilder(),
          TargetPlatform.windows: WoodPageTransitionsBuilder(),
          TargetPlatform.fuchsia: WoodPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        // Şeffaf: ahşap zemin başlıkta da kesilmeden sürer. İçerik başlığın
        // altından başladığı için yazıyla çakışmaz.
        backgroundColor: Colors.transparent,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleTextStyle: headingStyle.copyWith(
          fontSize: 28,
          letterSpacing: -0.3,
        ),
      ),
      textTheme: TextTheme(
        titleLarge: headingStyle.copyWith(fontSize: 18),
        titleMedium: headingStyle.copyWith(fontSize: 16),
        titleSmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: p.ink,
        ),
        bodyLarge: TextStyle(color: p.ink),
        bodyMedium: TextStyle(fontSize: 14, color: p.slate, height: 1.35),
        bodySmall: TextStyle(fontSize: 12, color: p.slate, height: 1.3),
      ),
      cardTheme: CardThemeData(color: p.card),
      dividerTheme: DividerThemeData(color: p.line),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.nav,
        indicatorColor: indicator,
        height: 70,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.all(
          TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: p.ink,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? p.ink : p.slate, size: 24);
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: p.primary,
        side: BorderSide(color: p.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        // Seçili çipin yazısı zeminiyle birlikte değişmeli; yoksa aynı tonda
        // kalıp kutunun içinde kaybolur (mevsim ve kategori çipleri vb.).
        labelStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? p.onPrimary : p.ink,
          ),
        ),
        checkmarkColor: p.onPrimary,
        secondaryLabelStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontWeight: FontWeight.w600,
          color: p.onPrimary,
        ),
        iconTheme: IconThemeData(color: p.slate, size: 18),
        deleteIconColor: p.slate,
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.primary : p.card,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.onPrimary : p.ink,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: p.line)),
        ),
      ),
      // Pasif düğmenin yazısı da okunur kalır (varsayılan çok silik).
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.line : null,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.slate : null,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          backgroundColor: p.card,
          side: BorderSide(color: p.line),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onPrimary : p.slate,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.line,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.transparent
              : p.slate.withValues(alpha: 0.5),
        ),
      ),
      listTileTheme: ListTileThemeData(iconColor: p.ink),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.primary,
        contentTextStyle: TextStyle(
          fontFamily: AppFonts.body,
          color: p.onPrimary,
          fontSize: 14,
        ),
        actionTextColor: p.onPrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.primary, width: 1.6),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: headingStyle.copyWith(fontSize: 19),
      ),
    );
  }
}
