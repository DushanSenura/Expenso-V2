import 'dart:convert';

import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/features/authentication/domain/pin_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late MemorySecretStore store;
  late SharedPreferences prefs;
  late DateTime clock;
  late PinService svc;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = MemorySecretStore();
    clock = DateTime(2026, 1, 1);
    svc = PinService(
      store,
      prefs,
      hasher: const PinHasher(iterations: 50),
      now: () => clock,
    );
  });

  test('PIN is never stored in plaintext', () async {
    await svc.setPin('123456');
    expect(await svc.hasPin(), isTrue);
    for (final v in store.data.values) {
      expect(v.contains('123456'), isFalse);
      expect(
        utf8.decode(base64Decode(v), allowMalformed: true),
        isNot('123456'),
      );
    }
  });

  test('verifies correct and rejects wrong PIN', () async {
    await svc.setPin('123456');
    expect((await svc.verify('123456')).result, PinResult.ok);
    final bad = await svc.verify('000000');
    expect(bad.result, PinResult.wrong);
    expect(bad.attemptsLeft, 4);
  });

  test('locks out after repeated failures and recovers with time', () async {
    await svc.setPin('123456');
    for (var i = 0; i < 4; i++) {
      await svc.verify('000000');
    }
    expect((await svc.verify('000000')).result, PinResult.lockedOut);
    // Correct PIN is refused while locked out.
    expect((await svc.verify('123456')).result, PinResult.lockedOut);
    clock = clock.add(const Duration(seconds: 31));
    expect((await svc.verify('123456')).result, PinResult.ok);
  });

  test('rejects malformed PINs and clear removes the PIN', () async {
    expect(() => svc.setPin('12'), throwsArgumentError);
    await svc.setPin('123456');
    await svc.clear();
    expect(await svc.hasPin(), isFalse);
  });

  test('same PIN produces different hashes (random salt)', () {
    const h = PinHasher(iterations: 10);
    expect(h.hash('123456', h.newSalt()), isNot(h.hash('123456', h.newSalt())));
  });
}
