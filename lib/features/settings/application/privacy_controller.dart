import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';

/// "Hide balances" privacy mode, persisted across launches.
class PrivacyController extends Notifier<bool> {
  static const _key = 'hide_balances';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(_key) ?? false;

  Future<void> set(bool hidden) async {
    state = hidden;
    await ref.read(sharedPreferencesProvider).setBool(_key, hidden);
  }

  Future<void> toggle() => set(!state);
}

final hideBalancesProvider = NotifierProvider<PrivacyController, bool>(
  PrivacyController.new,
);
