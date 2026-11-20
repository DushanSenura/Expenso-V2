import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/features/authentication/domain/credential_service.dart';
import 'package:expenso_v2/features/authentication/domain/pin_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late CredentialService svc;
  late MemorySecretStore store;
  var now = DateTime(2026, 1, 1);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = MemorySecretStore();
    now = DateTime(2026, 1, 1);
    svc = CredentialService(
      store,
      await SharedPreferences.getInstance(),
      hasher: const PinHasher(iterations: 10),
      now: () => now,
    );
  });

  test('stores only a hash, never the password', () async {
    await svc.set('Dee@Example.com', 'correct horse');
    expect(await svc.hasCredentials(), isTrue);
    expect(store.data.values.any((v) => v.contains('correct horse')), isFalse);
  });

  test('matches email case-insensitively and the exact password', () async {
    await svc.set('Dee@Example.com', 'correct horse');
    expect(
      (await svc.verify(' dee@example.com ', 'correct horse')).result,
      PinResult.ok,
    );
    expect(
      (await svc.verify('dee@example.com', 'wrong pass!')).result,
      PinResult.wrong,
    );
    expect(
      (await svc.verify('other@example.com', 'correct horse')).result,
      PinResult.wrong,
    );
  });

  test('locks out after repeated failures, then recovers', () async {
    await svc.set('a@b.co', 'password123');
    PinCheck r = const PinCheck(PinResult.wrong);
    for (var i = 0; i < CredentialService.maxFreeAttempts; i++) {
      r = await svc.verify('a@b.co', 'nope-nope');
    }
    expect(r.result, PinResult.lockedOut);
    expect(
      (await svc.verify('a@b.co', 'password123')).result,
      PinResult.lockedOut,
    );
    now = now.add(const Duration(minutes: 5));
    expect((await svc.verify('a@b.co', 'password123')).result, PinResult.ok);
  });

  test('rejects short passwords', () async {
    expect(() => svc.setPassword('short'), throwsArgumentError);
  });
}
