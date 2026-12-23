import 'package:flutter/material.dart';

/// Semantic colour tokens for Expenso V2. Feature screens must read colours
/// from here (or from the theme), never hard-code hex values.
class AppColors {
  const AppColors._();

  // Brand
  static const Color primaryBlue = Color(0xFF2563EB);
  static const Color cyan = Color(0xFF22D3EE);
  static const Color cyanLight = Color(0xFF06B6D4);
  static const Color mint = Color(0xFF2EE6C5);
  static const Color mintLight = Color(0xFF10BFA7);
  static const Color lavender = Color(0xFFA78BFA);

  // Dark
  static const Color darkBackground = Color(0xFF07152E);
  static const Color darkSurface = Color(0xFF11264A);
  static const Color darkText = Color(0xFFF8FAFC);
  static const Color darkTextSecondary = Color(0xFF94A3B8);

  // Light
  static const Color lightBackground = Color(0xFFF3F7FD);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightText = Color(0xFF0F172A);
  static const Color lightTextSecondary = Color(
    0xFF566277,
  ); // spec #64748B darkened to reach WCAG AA (4.5:1)

  // Semantic finance colours
  static const Color income = Color(0xFF10B981);
  static const Color expense = Color(0xFFF43F5E);
  static const Color transfer = Color(0xFF38BDF8);
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
}

/// Theme extension giving widgets brightness-aware surface tokens.
@immutable
class ExpensoPalette extends ThemeExtension<ExpensoPalette> {
  const ExpensoPalette({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.textPrimary,
    required this.textSecondary,
    required this.clayHighlight,
    required this.clayShadow,
    required this.glassFill,
    required this.glassBorder,
    required this.solidFill,
    required this.solidBorder,
    required this.isDark,
  });

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color textPrimary;
  final Color textSecondary;
  final Color clayHighlight;
  final Color clayShadow;
  final Color glassFill;
  final Color glassBorder;

  /// Opaque card fill and outline used when transparency is reduced. The
  /// outline keeps at least 3:1 contrast with the page and the fill (WCAG
  /// 1.4.11), so cards stay distinguishable without blur or translucency.
  final Color solidFill;
  final Color solidBorder;
  final bool isDark;

  static const dark = ExpensoPalette(
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    surfaceHigh: Color(0xFF17315C),
    textPrimary: AppColors.darkText,
    textSecondary: AppColors.darkTextSecondary,
    clayHighlight: Color(0x1FFFFFFF),
    clayShadow: Color(0x99020817),
    glassFill: Color(0x2EFFFFFF),
    glassBorder: Color(0x40FFFFFF),
    solidFill: Color(0xFF17315C),
    solidBorder: Color(0xFF6280B3),
    isDark: true,
  );

  static const light = ExpensoPalette(
    background: AppColors.lightBackground,
    surface: AppColors.lightSurface,
    surfaceHigh: Color(0xFFEAF1FC),
    textPrimary: AppColors.lightText,
    textSecondary: AppColors.lightTextSecondary,
    clayHighlight: Color(0xFFFFFFFF),
    clayShadow: Color(0x2E1E40AF),
    glassFill: Color(0xB3FFFFFF),
    glassBorder: Color(0xCCFFFFFF),
    solidFill: Color(0xFFFFFFFF),
    solidBorder: Color(0xFF7C8BA3),
    isDark: false,
  );

  @override
  ExpensoPalette copyWith({bool? isDark}) => isDark == true ? dark : light;

  @override
  ExpensoPalette lerp(ThemeExtension<ExpensoPalette>? other, double t) {
    if (other is! ExpensoPalette) return this;
    return t < 0.5 ? this : other;
  }
}

extension PaletteContext on BuildContext {
  ExpensoPalette get palette => Theme.of(this).extension<ExpensoPalette>()!;
}
