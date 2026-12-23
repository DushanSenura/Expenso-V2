import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

/// PBKDF2-HMAC-SHA256 hashing for the app-lock PIN. Plaintext PINs are never
/// stored; only `salt` and `hash` are persisted (in secure storage).
class PinHasher {
  const PinHasher({this.iterations = currentIterations});

  /// Cost used for new hashes.
  static const currentIterations = 100000;

  /// Cost of hashes written before the iteration count was stored.
  static const legacyIterations = 10000;

  /// Above this the work runs off the UI isolate so the keypad never freezes.
  static const _isolateThreshold = 50000;

  final int iterations;

  /// Same hash with another cost, e.g. to verify a legacy record.
  PinHasher withIterations(int n) => PinHasher(iterations: n);

  Future<Uint8List> hashAsync(String secret, Uint8List salt) =>
      iterations >= _isolateThreshold
      ? compute(_hashJob, (secret, salt, iterations))
      : Future.value(hash(secret, salt));

  Future<bool> verifyAsync(
    String secret,
    Uint8List salt,
    Uint8List expected,
  ) async => _equal(await hashAsync(secret, salt), expected);

  static Uint8List _hashJob((String, Uint8List, int) a) =>
      PinHasher(iterations: a.$3).hash(a.$1, a.$2);

  static bool _equal(Uint8List actual, Uint8List expected) {
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  Uint8List newSalt([Random? random]) {
    final r = random ?? Random.secure();
    return Uint8List.fromList(List.generate(16, (_) => r.nextInt(256)));
  }

  Uint8List hash(String pin, Uint8List salt) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    final block = Uint8List(salt.length + 4)..setAll(0, salt);
    block[salt.length + 3] = 1; // block index 1 (single 32-byte block)
    var u = Uint8List.fromList(hmac.convert(block).bytes);
    final result = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < result.length; j++) {
        result[j] ^= u[j];
      }
    }
    return result;
  }

  /// Constant-time comparison.
  bool verify(String pin, Uint8List salt, Uint8List expected) {
    return _equal(hash(pin, salt), expected);
  }
}
