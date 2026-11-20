import 'package:flutter/material.dart';
import 'chart_transitions.dart';

import '../../core/money/money.dart';
import 'motion_tokens.dart';

/// Animates a [Money] value by tweening its minor units (integer-rounded).
class AnimatedMoneyText extends StatelessWidget {
  const AnimatedMoneyText({
    super.key,
    required this.money,
    this.style,
    this.hidden = false,
  });
  final Money money;
  final TextStyle? style;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden) return Text('••••••', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: money.minorUnits.toDouble()),
      duration: ChartMotion.duration(context),
      curve: Motion.ease,
      builder: (_, v, _) =>
          Text(Money(v.round(), money.currency).format(), style: style),
    );
  }
}
