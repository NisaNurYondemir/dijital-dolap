import 'package:flutter/material.dart';

/// Sunucunun gönderdiği "hsl(210,40%,60%)" metnini renge çevirir.
Color colorFromHsl(String? text, {Color fallback = const Color(0xFFCCCCCC)}) {
  if (text == null) return fallback;
  final m = RegExp(r'hsl\(\s*([\d.]+)\s*,\s*([\d.]+)%\s*,\s*([\d.]+)%\s*\)')
      .firstMatch(text);
  if (m == null) return fallback;
  final h = double.parse(m.group(1)!) % 360;
  final s = (double.parse(m.group(2)!) / 100).clamp(0.0, 1.0);
  final l = (double.parse(m.group(3)!) / 100).clamp(0.0, 1.0);
  return HSLColor.fromAHSL(1, h, s, l).toColor();
}
