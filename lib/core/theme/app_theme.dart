import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_typography.dart';

class AppTheme {
  static const List<String> fallbackFonts = AppTypography.fallback;

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'Cairo',
      fontFamilyFallback: fallbackFonts,
      scaffoldBackgroundColor: AppColors.parchment,
      primaryColor: AppColors.primary,
      colorScheme: ColorScheme.light(
        primary: AppColors.primary,
        onPrimary: Colors.white,
        secondary: AppColors.gold,
        onSecondary: AppColors.primaryDark,
        surface: AppColors.cardLight,
        onSurface: AppColors.textDark,
        outline: AppColors.gold.withValues(alpha: 0.3),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.goldLight,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: AppTypography.cairo(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: AppColors.goldLight,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardLight,
        elevation: 3,
        shadowColor: AppColors.primaryDark.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.2), width: 1),
        ),
      ),
      textTheme: TextTheme(
        displayLarge: AppTypography.amiri(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: AppColors.textDark,
          height: 1.8,
        ),
        headlineMedium: AppTypography.cairo(
          fontSize: 22,
          fontWeight: FontWeight.bold,
          color: AppColors.primary,
        ),
        titleLarge: AppTypography.cairo(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textDark,
        ),
        bodyLarge: AppTypography.cairo(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: AppColors.textDark,
          height: 1.6,
        ),
        bodyMedium: AppTypography.cairo(
          fontSize: 14,
          color: AppColors.textMuted,
        ),
      ),
    );
  }

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Cairo',
      fontFamilyFallback: fallbackFonts,
      scaffoldBackgroundColor: AppColors.darkBackground,
      primaryColor: AppColors.primaryLight,
      colorScheme: ColorScheme.dark(
        primary: AppColors.primaryLight,
        onPrimary: Colors.white,
        secondary: AppColors.gold,
        onSecondary: Colors.black,
        surface: AppColors.darkSurface,
        onSurface: AppColors.textLight,
        outline: AppColors.gold.withValues(alpha: 0.2),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.darkSurface,
        foregroundColor: AppColors.goldLight,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: AppTypography.cairo(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: AppColors.goldLight,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.darkCard,
        elevation: 4,
        shadowColor: Colors.black45,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.25), width: 1),
        ),
      ),
      textTheme: TextTheme(
        displayLarge: AppTypography.amiri(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: AppColors.textLight,
          height: 1.8,
        ),
        headlineMedium: AppTypography.cairo(
          fontSize: 22,
          fontWeight: FontWeight.bold,
          color: AppColors.goldLight,
        ),
        titleLarge: AppTypography.cairo(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textLight,
        ),
        bodyLarge: AppTypography.cairo(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: AppColors.textLight,
          height: 1.6,
        ),
        bodyMedium: AppTypography.cairo(
          fontSize: 14,
          color: Colors.white70,
        ),
      ),
    );
  }
}
