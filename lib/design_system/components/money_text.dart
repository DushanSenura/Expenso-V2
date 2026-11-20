import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';
import '../../core/money/money.dart';

/// Static money label that honours privacy mode and uses tabular figures.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.money, {
    super.key,
    this.style,
    this.hidden = false,
    this.color,
  });
  final Money money;
  final TextStyle? style;
  final bool hidden;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyMedium;
    return Text(
      hidden ? '•••••' : money.format(),
      style: base?.copyWith(fontFeatures: AppTypography.tabular, color: color),
    );
  }
}
