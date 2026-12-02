import 'package:flutter/material.dart';

/// Offline-first typography helpers backed by bundled Cairo, Amiri, and AmiriQuran fonts.
class AppTypography {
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

  static TextStyle quran({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    Color? backgroundColor,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: 'AmiriQuran',
      fontFamilyFallback: const ['Amiri', 'Cairo', 'sans-serif'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      backgroundColor: backgroundColor,
      height: height,
      letterSpacing: letterSpacing,
    );
  }
}
