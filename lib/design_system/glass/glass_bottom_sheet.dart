import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';
import '../motion/motion_tokens.dart';
import 'glass_card.dart';

/// Liquid-glass modal bottom sheet: floating, rounded, blurred, with a drag
/// handle. Its content is wrapped in a safe area and scrolls if it is taller
/// than the screen.
Future<T?> showGlassBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? semanticLabel,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.d(context, Motion.sheet),
      reverseDuration: Motion.d(context, Motion.small),
      curve: Motion.ease,
    ),
    builder: (c) => Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: semanticLabel != null,
      label: semanticLabel,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: GlassCard(
          radius: AppRadii.lg,
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: AppSpacing.lg,
              right: AppSpacing.lg,
              top: AppSpacing.sm,
              bottom: AppSpacing.lg + MediaQuery.viewInsetsOf(c).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: Theme.of(c).dividerColor,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
                builder(c),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
