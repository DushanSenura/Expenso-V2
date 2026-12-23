import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/security/pin_hasher.dart';
import '../../../core/security/secret_store.dart';
import 'pin_service.dart';

/// The email + password the user chose when creating their profile. They are
/// used only to recover from a forgotten PIN, entirely on this device.
///
/// The password is never stored: only a salted PBKDF2 hash, in secure
/// storage. Repeated wrong attempts trigger the same escalating lockout as the
/// PIN.
class CredentialService {
  CredentialService(
    this._store,
    this._prefs, {
    this._hasher = const PinHasher(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const minPasswordLength = 8;
  static const maxFreeAttempts = 5;
  static const _kEmail = 'cred_email';
  static const _kSalt = 'cred_salt';
  static const _kHash = 'cred_hash';
  static const _kIter = 'cred_iter';
  static const _kFails = 'cred_fail_count';
  static const _kLockUntil = 'cred_lock_until';

  final SecretStore _store;
  final SharedPreferences _prefs;
  final PinHasher _hasher;
  final DateTime Function() _now;

  static String normalizeEmail(String e) => e.trim().toLowerCase();

  Future<bool> hasCredentials() async =>
      await _store.read(_kHash) != null && await _store.read(_kEmail) != null;

  Future<String?> email() => _store.read(_kEmail);

  Future<void> setEmail(String email) =>
      _store.write(_kEmail, normalizeEmail(email));

  Future<void> setPassword(String password) async {
    if (password.length < minPasswordLength) {
      throw ArgumentError(
        'Password must be at least $minPasswordLength characters',
      );
    }
    final salt = _hasher.newSalt();
    await _store.write(_kSalt, base64Encode(salt));
    await _store.write(
      _kHash,
      base64Encode(await _hasher.hashAsync(password, salt)),
    );
    await _store.write(_kIter, '${_hasher.iterations}');
    await _reset();
  }

  Future<void> set(String email, String password) async {
    await setEmail(email);
    await setPassword(password);
  }

  Future<PinCheck> verify(String email, String password) async {
    final until = _prefs.getInt(_kLockUntil) ?? 0;
    final nowMs = _now().millisecondsSinceEpoch;
    if (until > nowMs) {
      return PinCheck(
        PinResult.lockedOut,
        retryAfter: Duration(milliseconds: until - nowMs),
      );
    }
    final storedEmail = await _store.read(_kEmail);
    final salt = await _store.read(_kSalt);
    final hash = await _store.read(_kHash);
    if (storedEmail == null || salt == null || hash == null) {
      return const PinCheck(PinResult.wrong);
    }
    // Check both fields every time so the answer never says which was wrong.
    final stored =
        int.tryParse(await _store.read(_kIter) ?? '') ??
        PinHasher.legacyIterations;
    final passwordOk = await _hasher
        .withIterations(stored)
        .verifyAsync(password, base64Decode(salt), base64Decode(hash));
    final emailOk = normalizeEmail(email) == storedEmail;
    if (passwordOk && emailOk) {
      if (stored < _hasher.iterations) await setPassword(password);
      await _reset();
      return const PinCheck(PinResult.ok);
    }
    final fails = (_prefs.getInt(_kFails) ?? 0) + 1;
    await _prefs.setInt(_kFails, fails);
    if (fails >= maxFreeAttempts) {
      final exp = (fails - maxFreeAttempts).clamp(0, 6);
      final delay = Duration(seconds: 30 * (1 << exp));
      await _prefs.setInt(
        _kLockUntil,
        _now().add(delay).millisecondsSinceEpoch,
      );
      return PinCheck(PinResult.lockedOut, retryAfter: delay);
    }
    return PinCheck(PinResult.wrong, attemptsLeft: maxFreeAttempts - fails);
  }

  Future<void> clear() async {
    await _store.delete(_kEmail);
    await _store.delete(_kSalt);
    await _store.delete(_kHash);
    await _store.delete(_kIter);
    await _reset();
  }

  Future<void> _reset() async {
    await _prefs.remove(_kFails);
    await _prefs.remove(_kLockUntil);
  }
}
