import 'dart:convert';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/features/authentication/domain/credential_service.dart';
import 'package:expenso_v2/features/authentication/domain/pin_service.dart';
import 'package:expenso_v2/features/settings/application/screen_protection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Recorder implements ScreenProtectionGateway {
  final calls = <bool>[];
  @override
  bool get supported => true;
  @override
  Future<void> setProtected(bool on) async => calls.add(on);
}

void main() {
  group('screen protection', () {
    Future<(ProviderContainer, _Recorder, SharedPreferences)> make(
      Map<String, Object> initial,
    ) async {
      SharedPreferences.setMockInitialValues(initial);
      final prefs = await SharedPreferences.getInstance();
      final rec = _Recorder();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          screenProtectionGatewayProvider.overrideWithValue(rec),
        ],
      );
      addTearDown(c.dispose);
      return (c, rec, prefs);
    }

    test('is on by default and applied at startup', () async {
      final (c, rec, _) = await make({});
      expect(c.read(screenProtectionProvider), isTrue);
      await c.read(screenProtectionProvider.notifier).apply();
      expect(rec.calls, [true]);
    });

    test('the choice persists and reaches the platform', () async {
      final (c, rec, prefs) = await make({});
      await c.read(screenProtectionProvider.notifier).set(false);
      expect(c.read(screenProtectionProvider), isFalse);
      expect(prefs.getBool(ScreenProtectionController.key), isFalse);
      expect(rec.calls, [false]);
    });

    test('a stored "off" is respected on the next launch', () async {
      final (c, rec, _) = await make({ScreenProtectionController.key: false});
      await c.read(screenProtectionProvider.notifier).apply();
      expect(rec.calls, [false]);
    });

    test('unsupported platforms report it so the switch is hidden', () {
      expect(const NoopScreenProtectionGateway().supported, isFalse);
    });
  });

  test('a legacy password hash verifies and is upgraded', () async {
    SharedPreferences.setMockInitialValues({});
    final store = MemorySecretStore();
    const legacy = PinHasher(iterations: PinHasher.legacyIterations);
    final salt = legacy.newSalt();
    store.data['cred_email'] = 'dee@example.com';
    store.data['cred_salt'] = base64Encode(salt);
    store.data['cred_hash'] = base64Encode(legacy.hash('correct horse', salt));
    final svc = CredentialService(
      store,
      await SharedPreferences.getInstance(),
      hasher: const PinHasher(iterations: 20000),
    );
    expect(
      (await svc.verify('dee@example.com', 'wrong pass!')).result,
      PinResult.wrong,
    );
    expect(
      (await svc.verify('dee@example.com', 'correct horse')).result,
      PinResult.ok,
    );
    expect(store.data['cred_iter'], '20000');
    expect(
      (await svc.verify('dee@example.com', 'correct horse')).result,
      PinResult.ok,
    );
  });

  test('hashing at the production cost works off the UI isolate', () async {
    const h = PinHasher();
    final salt = h.newSalt();
    final a = await h.hashAsync('123456', salt);
    expect(a, h.hash('123456', salt)); // identical result either way
    expect(await h.verifyAsync('123456', salt, a), isTrue);
    expect(await h.verifyAsync('654321', salt, a), isFalse);
  });
}
