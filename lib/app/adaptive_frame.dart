import 'package:flutter/material.dart';

import '../features/settings/application/accessibility_controller.dart';

/// Merges the in-app "Reduce motion" and "Reduce transparency" switches with
/// the system settings: either source turns the behaviour on. Applied above
/// the navigator so every screen, sheet and dialog sees it.
class AdaptiveFrame extends StatelessWidget {
  const AdaptiveFrame({super.key, required this.prefs, required this.child});
  final AccessibilityPrefs prefs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        disableAnimations: mq.disableAnimations || prefs.reduceMotion,
        highContrast: mq.highContrast || prefs.reduceTransparency,
      ),
      child: child,
    );
  }
}

/// Keeps pushed screens (forms, details, settings) in a readable centred
/// column on wide windows. The first route is the tab shell, which lays
/// itself out for the full width.
Widget readableWidth(
  BuildContext context,
  Widget child, {
  double maxWidth = 840,
}) {
  if (ModalRoute.of(context)?.isFirst ?? true) return child;
  return ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    ),
  );
}
