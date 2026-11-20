import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../motion/motion_tokens.dart';

/// Expenso's loading animation: three brand-coloured dots that rise and fall
/// in a wave. Under reduced motion it is a static row of dots.
class BrandLoader extends StatefulWidget {
  const BrandLoader({super.key, this.size = 12, this.label = 'Loading'});

  /// Diameter of each dot.
  final double size;
  final String label;

  @override
  State<BrandLoader> createState() => _BrandLoaderState();
}

class _BrandLoaderState extends State<BrandLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _started = false;

  static const _colors = [
    AppColors.primaryBlue,
    AppColors.cyan,
    AppColors.mint,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = Motion.reduced(context);
    if (reduced && _started) {
      _c.stop();
      _started = false;
    } else if (!reduced && !_started) {
      _c.repeat();
      _started = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return Semantics(
      label: widget.label,
      liveRegion: true,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: s * 0.3),
                  child: Transform.translate(
                    offset: Offset(0, -_lift(i) * s),
                    child: Opacity(
                      opacity: 0.55 + 0.45 * _lift(i),
                      child: Container(
                        width: s,
                        height: s,
                        decoration: BoxDecoration(
                          color: _colors[i],
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 0..1 wave, each dot a third of a cycle behind the previous one.
  double _lift(int i) {
    if (!_started) return 0;
    final phase = (_c.value - i / 3) % 1.0;
    return math.max(0, math.sin(phase * 2 * math.pi)) * 0.9;
  }
}
