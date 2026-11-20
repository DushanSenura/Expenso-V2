import 'package:flutter/material.dart';

import '../router/transitions.dart';
import 'app_colors.dart';
import 'app_tokens.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(ExpensoPalette.light, Brightness.light);
  static ThemeData dark() => _build(ExpensoPalette.dark, Brightness.dark);

  static ThemeData _build(ExpensoPalette p, Brightness b) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.primaryBlue,
          brightness: b,
        ).copyWith(
          // Dark surfaces need the lighter accent for readable links and buttons.
          primary: p.isDark ? AppColors.cyan : AppColors.primaryBlue,
          onPrimary: p.isDark ? AppColors.darkBackground : Colors.white,
          secondary: p.isDark ? AppColors.cyan : AppColors.cyanLight,
          tertiary: p.isDark ? AppColors.mint : AppColors.mintLight,
          surface: p.surface,
          error: AppColors.error,
        );
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      textTheme: AppTypography.textTheme(p.textPrimary, p.textSecondary),
      extensions: [p],
      pageTransitionsTheme: sharedAxisPageTransitions,
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
      ),
      focusColor: AppColors.cyan.withValues(alpha: 0.25),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: p.textPrimary,
      ),
    );
  }
}
