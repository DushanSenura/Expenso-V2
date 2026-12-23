import 'dart:ui';

import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';

/// Liquid-glass surface: backdrop blur, translucent fill, luminous border.
/// With "Reduce transparency" (or the OS high-contrast setting) it becomes an
/// opaque card with a clearly visible outline and no blur: readable, and
/// cheaper to draw on older devices.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.radius = AppRadii.lg,
    this.padding = EdgeInsets.zero,
    this.blur = 22,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduce = MediaQuery.of(context).highContrast;
    final shape = BorderRadius.circular(radius);
    final decorated = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: shape,
        color: reduce ? p.solidFill : null,
        border: Border.all(
          color: reduce ? p.solidBorder : p.glassBorder,
          width: reduce ? 1.5 : 1,
        ),
        gradient: reduce
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.glassBorder.withValues(alpha: 0.35), p.glassFill],
              ),
      ),
      child: child,
    );
    if (reduce) return ClipRRect(borderRadius: shape, child: decorated);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: decorated,
      ),
    );
  }
}
