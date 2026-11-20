import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/chart_transitions.dart';

import '../../app/theme/app_colors.dart';
import '../motion/motion_tokens.dart';

/// Animated circular progress indicator. [value] is 0..1 (clamped).
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.color,
    this.size = 72,
    this.stroke = 8,
    this.child,
    this.semanticLabel,
  });

  /// What the ring measures, read by screen readers ("Groceries budget").
  final String? semanticLabel;
  final double value;
  final Color color;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final track = context.palette.textSecondary.withValues(alpha: 0.18);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 1).toDouble()),
      duration: ChartMotion.duration(context),
      curve: Motion.ease,
      builder: (_, v, _) => Semantics(
        label: semanticLabel ?? 'Progress',
        value: '${(value.clamp(0, 1) * 100).round()}%',
        excludeSemantics: true,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(v, color, track, stroke),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track, this.stroke);
  final double value;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, base..color = track);
    if (value > 0) {
      canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        base..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}
