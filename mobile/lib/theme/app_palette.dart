import 'package:flutter/material.dart';

/// Uygulamanın renkleri. Açık tema "pudra ve gül kurusu", koyu tema
/// "ceviz ve şeftali" tonlarındadır.
///
/// Ekranlar renkleri `context.colors` ile okur; tema değişince yeniden
/// çizilirler. Her zemin renginin üstüne yazılacak rengi de buradadır
/// (ör. [primary] üstüne [onPrimary]); yazı kutunun içinde kaybolmasın diye
/// çiftler birlikte kullanılmalı.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.card,
    required this.nav,
    required this.line,
    required this.ink,
    required this.slate,
    required this.accent,
    required this.primary,
    required this.onPrimary,
    required this.tile,
    required this.onTile,
    required this.heroStart,
    required this.heroEnd,
    required this.planStart,
    required this.planEnd,
    required this.onPlan,
    required this.planGlow,
    required this.shadow,
    required this.success,
    required this.successSurface,
    required this.warning,
    required this.warningSurface,
    required this.danger,
    required this.dangerSurface,
    required this.doorGroove,
    required this.doorHighlight,
    required this.woodAsset,
    required this.doorAsset,
  });

  /// Sayfa zemini (ahşap dokunun ortalama rengi).
  final Color background;

  /// Kart, pencere ve kutu yüzeyleri.
  final Color card;

  /// Alt gezinme çubuğu.
  final Color nav;

  /// İnce çizgiler ve kenarlıklar.
  final Color line;

  /// Ana metin ve ikonlar.
  final Color ink;

  /// İkincil metin.
  final Color slate;

  /// Vurgu rengi (küçük ikon, çubuk, yıldız).
  final Color accent;

  /// Dolu düğme ve seçili kutu zemini; üstüne [onPrimary] yazılır.
  final Color primary;
  final Color onPrimary;

  /// Kıyafet fotoğraflarının zemini. Siyah parçalar kaybolmasın diye koyu
  /// temada da açık kalır; üstüne [onTile] yazılır.
  final Color tile;
  final Color onTile;

  /// Hava durumu gibi öne çıkan kartların geçişi; üstüne beyaz yazılır.
  final Color heroStart;
  final Color heroEnd;

  /// Planlı günlerin geçişi; üstüne [onPlan] yazılır.
  final Color planStart;
  final Color planEnd;
  final Color onPlan;
  final Color planGlow;

  final Color shadow;

  final Color success;
  final Color successSurface;
  final Color warning;
  final Color warningSurface;
  final Color danger;
  final Color dangerSurface;

  /// Açılıştaki dolap kapağının oyma çizgileri.
  final Color doorGroove;
  final Color doorHighlight;

  /// Zemin ve kapak ahşap dokuları.
  final String woodAsset;
  final String doorAsset;

  LinearGradient get heroGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroStart, heroEnd],
  );

  LinearGradient get planGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [planStart, planEnd],
  );

  static const light = AppPalette(
    background: Color(0xFFEFE5DF),
    card: Color(0xFFFAF4F0),
    nav: Color(0xFFF6EEE9),
    line: Color(0xFFE2D3CB),
    ink: Color(0xFF46322E),
    slate: Color(0xFF7B635B),
    accent: Color(0xFFA8655A),
    primary: Color(0xFF7C4C45),
    onPrimary: Color(0xFFFFF8F5),
    tile: Color(0xFFF1E8E2),
    onTile: Color(0xFF46322E),
    heroStart: Color(0xFF98665C),
    heroEnd: Color(0xFF653F39),
    planStart: Color(0xFFF2D9CF),
    planEnd: Color(0xFFDDAE9F),
    onPlan: Color(0xFF33251B),
    planGlow: Color(0x22A08050),
    shadow: Color(0x142A1F18),
    success: Color(0xFF47703F),
    successSurface: Color(0xFFE6EDDD),
    warning: Color(0xFF95520F),
    warningSurface: Color(0xFFF8E7D2),
    danger: Color(0xFFB03A33),
    dangerSurface: Color(0xFFF8E0DB),
    doorGroove: Color(0xFF5E342A),
    doorHighlight: Color(0x66FFEDE2),
    woodAsset: 'assets/wood/background_light.jpg',
    doorAsset: 'assets/wood/door_light.jpg',
  );

  static const dark = AppPalette(
    background: Color(0xFF251915),
    card: Color(0xFF34241F),
    nav: Color(0xFF2C1D19),
    line: Color(0xFF503A33),
    ink: Color(0xFFF7EAE2),
    slate: Color(0xFFC6AA9E),
    accent: Color(0xFFE0A08A),
    primary: Color(0xFFE0A08A),
    onPrimary: Color(0xFF3A1D16),
    tile: Color(0xFFE8D6CB),
    onTile: Color(0xFF46322E),
    heroStart: Color(0xFF96604F),
    heroEnd: Color(0xFF55332A),
    planStart: Color(0xFFEBC4B0),
    planEnd: Color(0xFFCB8B76),
    onPlan: Color(0xFF3A271B),
    planGlow: Color(0x1AE0A890),
    shadow: Color(0x40000000),
    success: Color(0xFF9CCB90),
    successSurface: Color(0xFF2E3B27),
    warning: Color(0xFFF2B36B),
    warningSurface: Color(0xFF4A331C),
    danger: Color(0xFFF2A097),
    dangerSurface: Color(0xFF4F2723),
    doorGroove: Color(0xFF2A140E),
    doorHighlight: Color(0x38FFD9C0),
    woodAsset: 'assets/wood/background_dark.jpg',
    doorAsset: 'assets/wood/door_dark.jpg',
  );

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null || identical(this, other)) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: c(background, other.background),
      card: c(card, other.card),
      nav: c(nav, other.nav),
      line: c(line, other.line),
      ink: c(ink, other.ink),
      slate: c(slate, other.slate),
      accent: c(accent, other.accent),
      primary: c(primary, other.primary),
      onPrimary: c(onPrimary, other.onPrimary),
      tile: c(tile, other.tile),
      onTile: c(onTile, other.onTile),
      heroStart: c(heroStart, other.heroStart),
      heroEnd: c(heroEnd, other.heroEnd),
      planStart: c(planStart, other.planStart),
      planEnd: c(planEnd, other.planEnd),
      onPlan: c(onPlan, other.onPlan),
      planGlow: c(planGlow, other.planGlow),
      shadow: c(shadow, other.shadow),
      success: c(success, other.success),
      successSurface: c(successSurface, other.successSurface),
      warning: c(warning, other.warning),
      warningSurface: c(warningSurface, other.warningSurface),
      danger: c(danger, other.danger),
      dangerSurface: c(dangerSurface, other.dangerSurface),
      doorGroove: c(doorGroove, other.doorGroove),
      doorHighlight: c(doorHighlight, other.doorHighlight),
      woodAsset: t < 0.5 ? woodAsset : other.woodAsset,
      doorAsset: t < 0.5 ? doorAsset : other.doorAsset,
    );
  }
}

extension AppPaletteContext on BuildContext {
  /// Geçerli temanın renkleri.
  AppPalette get colors =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
