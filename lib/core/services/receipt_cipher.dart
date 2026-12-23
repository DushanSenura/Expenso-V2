import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encrypts receipt images at rest with AES-256-GCM.
///
/// File layout: `EXRC1` (5 bytes) + nonce (12) + ciphertext + tag (16). The
/// 5-byte magic doubles as a format version and lets legacy plaintext files
/// (written before encryption existed) be told apart and migrated.
///
/// The key is derived with HKDF-SHA256 from the database key, so there is no
/// second secret to lose: if the database key is lost, so are the receipts,
/// exactly as for the data they belong to.
class ReceiptCipher {
  ReceiptCipher._(this._key);

  /// Derives the receipt key from the 32-byte database key (hex).
  static Future<ReceiptCipher> fromDatabaseKey(String keyHex) async {
    final raw = Uint8List.fromList([
      for (var i = 0; i < keyHex.length; i += 2)
        int.parse(keyHex.substring(i, i + 2), radix: 16),
    ]);
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(raw),
      info: 'expenso-receipts-v1'.codeUnits,
    );
    return ReceiptCipher._(key);
  }

  final SecretKey _key;
  static const _magic = [0x45, 0x58, 0x52, 0x43, 0x31]; // "EXRC1"
  static const _nonceLength = 12;
  static final _algo = AesGcm.with256bits();

  /// Whether [data] is in the encrypted format (not a legacy plaintext image).
  static bool isEncrypted(Uint8List data) {
    if (data.length < _magic.length + _nonceLength + 16) return false;
    for (var i = 0; i < _magic.length; i++) {
      if (data[i] != _magic[i]) return false;
    }
    return true;
  }

  Future<Uint8List> encrypt(Uint8List plain) async {
    final box = await _algo.encrypt(plain, secretKey: _key);
    return Uint8List.fromList([
      ..._magic,
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  /// Throws [SecretBoxAuthenticationError] if the file was changed or the key
  /// is wrong.
  Future<Uint8List> decrypt(Uint8List data) async {
    final nonceEnd = _magic.length + _nonceLength;
    final macStart = data.length - 16;
    final box = SecretBox(
      data.sublist(nonceEnd, macStart),
      nonce: data.sublist(_magic.length, nonceEnd),
      mac: Mac(data.sublist(macStart)),
    );
    return Uint8List.fromList(await _algo.decrypt(box, secretKey: _key));
  }
}
