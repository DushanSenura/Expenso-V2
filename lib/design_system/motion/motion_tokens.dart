import 'package:flutter/material.dart';

class Motion {
  const Motion._();
  static const Duration press = Duration(milliseconds: 120);
  static const Duration small = Duration(milliseconds: 220);
  static const Duration page = Duration(milliseconds: 320);
  static const Duration sheet = Duration(milliseconds: 360);
  static const Duration chart = Duration(milliseconds: 500);
  static const Curve ease = Curves.easeOutCubic;
  static const Curve spring = Curves.easeOutBack;

  /// Honours the OS "reduce motion" accessibility setting.
  static bool reduced(BuildContext c) => MediaQuery.of(c).disableAnimations;
  static Duration d(BuildContext c, Duration base) =>
      reduced(c) ? Duration.zero : base;
}
