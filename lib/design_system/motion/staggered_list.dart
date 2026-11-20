import 'package:flutter/material.dart';

import 'motion_tokens.dart';

/// Fades and lifts [child] into place when first built, delayed by [index]
/// so a list appears as a cascade. Only the first [maxStagger] items are
/// delayed (long lists must not feel slow), and nothing animates when the
/// user asked for reduced motion.
class StaggeredEntrance extends StatelessWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.maxStagger = 8,
    this.step = const Duration(milliseconds: 45),
  });
  final int index;
  final Widget child;
  final int maxStagger;
  final Duration step;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    final delay = step * (index < maxStagger ? index : maxStagger);
    final total = Motion.small + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Motion.ease),
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, (1 - v) * 14), child: c),
      ),
      child: child,
    );
  }
}
