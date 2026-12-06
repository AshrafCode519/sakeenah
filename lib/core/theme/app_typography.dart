import 'package:flutter/material.dart';

/// Offline-first typography helpers backed by bundled Cairo, Amiri, and the
/// King Fahd Complex Hafs Uthmanic font for the Quran text.
class AppTypography {
  /// The King Fahd Complex Hafs font. The bundled Mushaf text is the
  /// Complex's own text for this font, so its marks (open tanween, small
  /// letters, pause signs, the ayah-end ornament U+06DD) draw as printed.
  static const String quranFamily = 'KFGQPCHafs';

  static const List<String> fallback = [
    'Cairo',
    'Amiri',
    'AmiriQuran',
    'Segoe UI',
    'Tahoma',
    'sans-serif',
  ];

  static TextStyle cairo({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: 'Cairo',
      fontFamilyFallback: fallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle amiri({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    Color? backgroundColor,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: 'Amiri',
      fontFamilyFallback: fallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      backgroundColor: backgroundColor,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  /// Quran text style. No weight or letter spacing on purpose: the Hafs
  /// font has a single weight (bold would be synthesized by thickening the
  /// outlines, which smears the small marks) and spacing breaks its joins.
  static TextStyle quran({
    double? fontSize,
    Color? color,
    Color? backgroundColor,
    double? height,
  }) {
    return TextStyle(
      fontFamily: quranFamily,
      // The Hafs font has no Latin letters and no ornate parentheses ﴿﴾.
      fontFamilyFallback: const ['AmiriQuran', 'Amiri', 'Cairo', 'sans-serif'],
      fontSize: fontSize,
      color: color,
      backgroundColor: backgroundColor,
      height: height,
    );
  }
}
