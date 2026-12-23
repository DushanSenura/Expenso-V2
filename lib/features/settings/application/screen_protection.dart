import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';

/// Asks the platform to hide the app's content from screenshots, screen
/// recording and the recent-apps preview (Android `FLAG_SECURE`).
abstract class ScreenProtectionGateway {
  bool get supported;
  Future<void> setProtected(bool on);
}

class NoopScreenProtectionGateway implements ScreenProtectionGateway {
  const NoopScreenProtectionGateway();
  @override
  bool get supported => false;
  @override
  Future<void> setProtected(bool on) async {}
}

class AndroidScreenProtectionGateway implements ScreenProtectionGateway {
  const AndroidScreenProtectionGateway();
  static const _channel = MethodChannel('com.novacoretechs.expenso/privacy');

  @override
  bool get supported => true;

  @override
  Future<void> setProtected(bool on) async {
    try {
      await _channel.invokeMethod<void>('setSecure', on);
    } on PlatformException {
      // Best effort: failing to set the flag must never block the app.
    } on MissingPluginException {
      // Native side not present (e.g. a test host).
    }
  }
}

final screenProtectionGatewayProvider = Provider<ScreenProtectionGateway>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? const AndroidScreenProtectionGateway()
      : const NoopScreenProtectionGateway(),
);

/// "Hide content from screenshots and the app switcher". On by default,
/// because this is a finance app; the user can turn it off.
class ScreenProtectionController extends Notifier<bool> {
  static const key = 'screen_protection';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(key) ?? true;

  /// Applies the stored choice to the platform (called at startup).
  Future<void> apply() =>
      ref.read(screenProtectionGatewayProvider).setProtected(state);

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPreferencesProvider).setBool(key, on);
    await apply();
  }
}

final screenProtectionProvider =
    NotifierProvider<ScreenProtectionController, bool>(
      ScreenProtectionController.new,
    );
