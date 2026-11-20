import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';

/// The account new transactions start with (null = first account).
class DefaultAccountController extends Notifier<String?> {
  static const _key = 'default_account_id';

  @override
  String? build() => ref.watch(sharedPreferencesProvider).getString(_key);

  Future<void> set(String? id) async {
    state = id;
    final p = ref.read(sharedPreferencesProvider);
    if (id == null) {
      await p.remove(_key);
    } else {
      await p.setString(_key, id);
    }
  }
}

final defaultAccountIdProvider =
    NotifierProvider<DefaultAccountController, String?>(
      DefaultAccountController.new,
    );
