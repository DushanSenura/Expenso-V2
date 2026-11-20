import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/motion/motion_tokens.dart';
import '../adaptive_frame.dart';

/// Fade-through: used when moving between unrelated areas (e.g. Reports).
CustomTransitionPage<void> fadeThroughPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: Motion.page,
    reverseTransitionDuration: Motion.small,
    transitionsBuilder: (context, animation, secondary, rawChild) {
      final child = readableWidth(context, rawChild);
      if (Motion.reduced(context)) return child;
      // drive() + CurveTween creates no listener-holding objects that would need
      // disposing (a CurvedAnimation built here would leak on every rebuild).
      final fadeIn = animation.drive(
        CurveTween(curve: const Interval(0.3, 1, curve: Curves.easeOut)),
      );
      return FadeTransition(
        opacity: fadeIn,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(fadeIn),
          child: child,
        ),
      );
    },
  );
}

/// Scale + fade growing from the bottom-right, where the floating add
/// button sits: used when opening the transaction form.
CustomTransitionPage<void> scaleFadePage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: Motion.sheet,
    reverseTransitionDuration: Motion.small,
    transitionsBuilder: (context, animation, secondary, rawChild) {
      final child = readableWidth(context, rawChild);
      if (Motion.reduced(context)) return child;
      final curved = animation.drive(CurveTween(curve: Motion.ease));
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          alignment: Alignment.bottomRight,
          scale: Tween(begin: 0.82, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shared-axis (horizontal) transition for page pushes: the incoming page
/// slides in a short distance while fading, the outgoing one slides away.
/// Installed as the app-wide page transition so every push feels the same.
class SharedAxisPageTransitionsBuilder extends PageTransitionsBuilder {
  const SharedAxisPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget rawChild,
  ) {
    final child = readableWidth(context, rawChild);
    if (Motion.reduced(context) || route.fullscreenDialog) {
      return FadeTransition(opacity: animation, child: child);
    }
    final enter = animation.drive(CurveTween(curve: Motion.ease));
    final exit = secondaryAnimation.drive(CurveTween(curve: Motion.ease));
    return SlideTransition(
      position: Tween(
        begin: Offset.zero,
        end: const Offset(-0.06, 0),
      ).animate(exit),
      child: FadeTransition(
        opacity: Tween(begin: 1.0, end: 0.0).animate(
          secondaryAnimation.drive(CurveTween(curve: const Interval(0, 0.6))),
        ),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(enter),
          child: FadeTransition(opacity: enter, child: child),
        ),
      ),
    );
  }
}

const sharedAxisPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: SharedAxisPageTransitionsBuilder(),
    TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(),
    TargetPlatform.windows: SharedAxisPageTransitionsBuilder(),
    TargetPlatform.macOS: SharedAxisPageTransitionsBuilder(),
    TargetPlatform.linux: SharedAxisPageTransitionsBuilder(),
    TargetPlatform.fuchsia: SharedAxisPageTransitionsBuilder(),
  },
);
