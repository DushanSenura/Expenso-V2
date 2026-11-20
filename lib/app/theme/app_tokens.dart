import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppSpacing {
  const AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class AppRadii {
  const AppRadii._();
  static const double sm = 12;
  static const double md = 20;
  static const double lg = 28;
  static const double pill = 999;
}

class AppGradients {
  const AppGradients._();
  static const LinearGradient brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.primaryBlue, AppColors.cyan],
  );
  static const LinearGradient mint = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.mintLight, AppColors.cyan],
  );
}

class AppShadows {
  const AppShadows._();

  /// Soft clay elevation: dark drop shadow + light top-left highlight.
  static List<BoxShadow> clay(ExpensoPalette p, {double depth = 1}) => [
    BoxShadow(
      color: p.clayShadow,
      blurRadius: 18 * depth,
      offset: Offset(0, 8 * depth),
    ),
    BoxShadow(
      color: p.clayHighlight,
      blurRadius: 8 * depth,
      offset: Offset(-3 * depth, -3 * depth),
    ),
  ];
}

class AppTypography {
  const AppTypography._();

  /// Tabular figures keep financial amounts aligned.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextTheme textTheme(Color primary, Color secondary) => TextTheme(
    displayLarge: TextStyle(
      fontSize: 36,
      fontWeight: FontWeight.w800,
      color: primary,
      fontFeatures: tabular,
    ),
    headlineMedium: TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w700,
      color: primary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: primary,
    ),
    bodyMedium: TextStyle(fontSize: 14, color: primary),
    bodySmall: TextStyle(fontSize: 12, color: secondary),
    labelLarge: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: primary,
    ),
  );
}
