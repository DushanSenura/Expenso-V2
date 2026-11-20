import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';

class AccessibilityPrefs {
  const AccessibilityPrefs({
    this.reduceMotion = false,
    this.reduceTransparency = false,
  });

  /// Extra to the operating system's "reduce motion" setting, never instead
  /// of it: either one turns non-essential animation off.
  final bool reduceMotion;

  /// Replaces blurred glass with solid surfaces for readability/performance.
  final bool reduceTransparency;

  AccessibilityPrefs copyWith({bool? reduceMotion, bool? reduceTransparency}) =>
      AccessibilityPrefs(
        reduceMotion: reduceMotion ?? this.reduceMotion,
        reduceTransparency: reduceTransparency ?? this.reduceTransparency,
      );
}

class AccessibilityController extends Notifier<AccessibilityPrefs> {
  static const _motion = 'reduce_motion';
  static const _transparency = 'reduce_transparency';

  @override
  AccessibilityPrefs build() {
    final p = ref.watch(sharedPreferencesProvider);
    return AccessibilityPrefs(
      reduceMotion: p.getBool(_motion) ?? false,
      reduceTransparency: p.getBool(_transparency) ?? false,
    );
  }

  Future<void> setReduceMotion(bool v) async {
    state = state.copyWith(reduceMotion: v);
    await ref.read(sharedPreferencesProvider).setBool(_motion, v);
  }

  Future<void> setReduceTransparency(bool v) async {
    state = state.copyWith(reduceTransparency: v);
    await ref.read(sharedPreferencesProvider).setBool(_transparency, v);
  }
}

final accessibilityProvider =
    NotifierProvider<AccessibilityController, AccessibilityPrefs>(
      AccessibilityController.new,
    );
