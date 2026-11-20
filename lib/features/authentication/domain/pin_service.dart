import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/security/pin_hasher.dart';
import '../../../core/security/secret_store.dart';

enum PinResult { ok, wrong, lockedOut }

class PinCheck {
  const PinCheck(this.result, {this.attemptsLeft = 0, this.retryAfter});
  final PinResult result;
  final int attemptsLeft;
  final Duration? retryAfter;
}

/// Creates and verifies the app-lock PIN. Brute force is slowed by an
/// escalating lockout after [maxFreeAttempts] consecutive failures.
class PinService {
  PinService(
    this._store,
    this._prefs, {
    this._hasher = const PinHasher(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const pinLength = 6;
  static const maxFreeAttempts = 5;
  static const _kSalt = 'pin_salt';
  static const _kHash = 'pin_hash';
  static const _kFails = 'pin_fail_count';
  static const _kLockUntil = 'pin_lock_until';

  final SecretStore _store;
  final SharedPreferences _prefs;
  final PinHasher _hasher;
  final DateTime Function() _now;

  Future<bool> hasPin() async => await _store.read(_kHash) != null;

  Future<void> setPin(String pin) async {
    if (!RegExp('^\\d{$pinLength}\$').hasMatch(pin)) {
      throw ArgumentError('PIN must be $pinLength digits');
    }
    final salt = _hasher.newSalt();
    await _store.write(_kSalt, base64Encode(salt));
    await _store.write(_kHash, base64Encode(_hasher.hash(pin, salt)));
    await _resetFailures();
  }

  Future<PinCheck> verify(String pin) async {
    final until = _prefs.getInt(_kLockUntil) ?? 0;
    final nowMs = _now().millisecondsSinceEpoch;
    if (until > nowMs) {
      return PinCheck(
        PinResult.lockedOut,
        retryAfter: Duration(milliseconds: until - nowMs),
      );
    }
    final salt = await _store.read(_kSalt);
    final hash = await _store.read(_kHash);
    if (salt == null || hash == null) return const PinCheck(PinResult.wrong);

    if (_hasher.verify(pin, base64Decode(salt), base64Decode(hash))) {
      await _resetFailures();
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
    await _store.delete(_kSalt);
    await _store.delete(_kHash);
    await _resetFailures();
  }

  Future<void> _resetFailures() async {
    await _prefs.remove(_kFails);
    await _prefs.remove(_kLockUntil);
  }
}
