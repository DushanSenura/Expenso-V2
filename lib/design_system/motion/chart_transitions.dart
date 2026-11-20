import 'package:flutter/material.dart';

import 'motion_tokens.dart';

/// One place for chart animation timing so every chart moves the same way
/// and stops moving under reduced motion.
class ChartMotion {
  const ChartMotion._();
  static Duration duration(BuildContext c) => Motion.d(c, Motion.chart);
  static const Curve curve = Motion.ease;
}
