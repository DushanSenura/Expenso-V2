import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PBKDF2-HMAC-SHA256 hashing for the app-lock PIN. Plaintext PINs are never
/// stored; only `salt` and `hash` are persisted (in secure storage).
class PinHasher {
  const PinHasher({this.iterations = 10000});
  final int iterations;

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
    final actual = hash(pin, salt);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }
}
