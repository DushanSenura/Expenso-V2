import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../motion/press_animation.dart';

/// Claymorphism surface: soft double shadow, subtle gradient, rounded corners.
class ClayCard extends StatelessWidget {
  const ClayCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.gradient,
    this.radius = AppRadii.md,
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  final double radius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient:
            gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [p.surfaceHigh, p.surface],
            ),
        boxShadow: AppShadows.clay(p),
      ),
      child: child,
    );
    if (onTap == null) return body;
    return PressAnimation(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: body,
    );
  }
}
