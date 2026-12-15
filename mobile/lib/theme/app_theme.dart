import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:dijital_dolap/theme/wood_background.dart';

class AppColors {
  // Ahşap / krem palet: koyu ceviz ana renk, krem zemin, bal-karamel vurgu.
  static const ink = Color(0xFF4A3426); // ana renk (ceviz)
  static const chalk = Color(0xFFF6EFE4); // arka plan (krem)
  static const thread = Color(0xFFC8955A); // vurgu (karamel / açık kahve)
  static const slate = Color(0xFF7D6A5B); // ikincil metin (sıcak gri-kahve)
  static const line = Color(0xFFE7DAC7); // ince çizgiler
  static const card = Color(0xFFFFFCF7); // kart ve yüzeyler (sıcak beyaz)
  static const oak = Color(0xFFB8854F); // meşe tonu (kapak, logo)

  /// Kartlarda kullanılan yumuşak gölge.
  static const shadow = Color(0x184A3426);

  /// Hava/öne çıkan kartların gradient'i (karamel → ceviz).
  static const weatherGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFA9784D), Color(0xFF5A3E2B)],
  );
}

class AppTheme {
  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.ink,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppColors.ink,
          onPrimary: Colors.white,
          secondary: AppColors.thread,
          onSecondary: AppColors.ink,
          surface: AppColors.card,
          onSurface: AppColors.ink,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      // Sayfa zemini şeffaf: her sayfanın arkasına silik ahşap desenli krem
      // zemin, sayfa geçişi tarafından çizilir (bkz. WoodPageTransitionsBuilder).
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: AppColors.chalk,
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
      appBarTheme: const AppBarTheme(
        // Opak krem: kaydırılan içerik başlığın altında görünmesin.
        backgroundColor: AppColors.chalk,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          color: AppColors.ink,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
        ),
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
          letterSpacing: -0.1,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          color: AppColors.slate,
          height: 1.35,
        ),
        bodySmall: TextStyle(fontSize: 12, color: AppColors.slate, height: 1.3),
      ),
      cardTheme: const CardThemeData(color: AppColors.card),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.oak,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.card,
        indicatorColor: AppColors.thread.withValues(alpha: 0.45),
        height: 70,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.ink : AppColors.slate,
            size: 24,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.card,
        selectedColor: AppColors.ink,
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        // Seçili çipin zemini koyu ceviz: yazı beyaza dönmeli, yoksa
        // koyu zeminde koyu yazı görünmez olur (mevsim çipleri vb.).
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.ink,
          ),
        ),
        checkmarkColor: Colors.white,
        secondaryLabelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        showCheckmark: false,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.ink, width: 1.6),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: const TextStyle(
          color: AppColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
