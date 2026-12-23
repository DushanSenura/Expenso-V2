import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/audit.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/security/secret_store.dart';
import '../../../core/security/pin_hasher.dart';
import '../data/biometric_service.dart';
import '../domain/credential_service.dart';
import '../domain/pin_service.dart';

final secretStoreProvider = Provider<SecretStore>(
  (_) => const PlatformSecretStore(),
);

/// Cost of PIN/password hashing; tests lower it.
final pinHasherProvider = Provider((_) => const PinHasher());
final biometricServiceProvider = Provider((_) => BiometricService());
final pinServiceProvider = Provider(
  (ref) => PinService(
    ref.watch(secretStoreProvider),
    ref.watch(sharedPreferencesProvider),
    hasher: ref.watch(pinHasherProvider),
  ),
);
final credentialServiceProvider = Provider(
  (ref) => CredentialService(
    ref.watch(secretStoreProvider),
    ref.watch(sharedPreferencesProvider),
    hasher: ref.watch(pinHasherProvider),
  ),
);

class SessionState {
  const SessionState({
    this.splashDone = false,
    this.onboardingDone = false,
    this.profileDone = false,
    this.lockEnabled = false,
    this.biometricsEnabled = false,
    this.autoLockSeconds = 60,
    this.locked = false,
  });
  final bool splashDone;
  final bool onboardingDone;
  final bool profileDone;
  final bool lockEnabled;
  final bool biometricsEnabled;

  /// Seconds in background before locking; 0 = lock immediately.
  final int autoLockSeconds;
  final bool locked;

  SessionState copyWith({
    bool? splashDone,
    bool? onboardingDone,
    bool? profileDone,
    bool? lockEnabled,
    bool? biometricsEnabled,
    int? autoLockSeconds,
    bool? locked,
  }) => SessionState(
    splashDone: splashDone ?? this.splashDone,
    onboardingDone: onboardingDone ?? this.onboardingDone,
    profileDone: profileDone ?? this.profileDone,
    lockEnabled: lockEnabled ?? this.lockEnabled,
    biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
    autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
    locked: locked ?? this.locked,
  );
}

/// App-wide launch/lock state: splash → onboarding → profile → (lock) → app.
class SessionController extends Notifier<SessionState> {
  static const _kOnboarding = 'onboarding_done';
  static const _kProfile = 'profile_done';
  static const _kLock = 'lock_enabled';
  static const _kBio = 'biometrics_enabled';
  static const _kAuto = 'auto_lock_seconds';

  DateTime? _pausedAt;

  @override
  SessionState build() {
    final p = ref.watch(sharedPreferencesProvider);
    final lock = p.getBool(_kLock) ?? false;
    return SessionState(
      onboardingDone: p.getBool(_kOnboarding) ?? false,
      profileDone: p.getBool(_kProfile) ?? false,
      lockEnabled: lock,
      biometricsEnabled: p.getBool(_kBio) ?? false,
      autoLockSeconds: p.getInt(_kAuto) ?? 60,
      locked: lock, // cold start with lock enabled begins locked
    );
  }

  void finishSplash() => state = state.copyWith(splashDone: true);

  Future<void> completeOnboarding() async {
    await ref.read(sharedPreferencesProvider).setBool(_kOnboarding, true);
    state = state.copyWith(onboardingDone: true);
  }

  Future<void> completeProfile() async {
    await ref.read(sharedPreferencesProvider).setBool(_kProfile, true);
    state = state.copyWith(profileDone: true);
  }

  /// Called after a PIN has been stored via [PinService.setPin].
  Future<void> enableLock() async {
    final changing = state.lockEnabled;
    await ref.read(sharedPreferencesProvider).setBool(_kLock, true);
    state = state.copyWith(lockEnabled: true);
    await _event(changing ? 'pin_changed' : 'pin_set');
  }

  /// Fire-and-forget: the audit entry must never delay or block unlocking,
  /// locking or resetting. [AppEventAuditing.auditEvent] swallows its errors.
  Future<void> _event(String action, [String? detail]) async {
    unawaited(
      ref.read(appDatabaseProvider).auditEvent('security', action, detail),
    );
  }

  /// [viaRecovery]: the PIN is being removed because the user proved their
  /// identity with the recovery email and password.
  Future<void> disableLock({bool viaRecovery = false}) async {
    final p = ref.read(sharedPreferencesProvider);
    await ref.read(pinServiceProvider).clear();
    await p.setBool(_kLock, false);
    await p.setBool(_kBio, false);
    state = state.copyWith(
      lockEnabled: false,
      biometricsEnabled: false,
      locked: false,
    );
    await _event(viaRecovery ? 'pin_reset_via_recovery' : 'pin_removed');
  }

  Future<void> setBiometrics(bool on) async {
    await ref.read(sharedPreferencesProvider).setBool(_kBio, on);
    state = state.copyWith(biometricsEnabled: on);
    await _event(on ? 'biometrics_enabled' : 'biometrics_disabled');
  }

  Future<void> setAutoLockSeconds(int s) async {
    await ref.read(sharedPreferencesProvider).setInt(_kAuto, s);
    final changed = s != state.autoLockSeconds;
    state = state.copyWith(autoLockSeconds: s);
    if (changed) await _event('auto_lock_changed', '${s}s');
  }

  void unlock() => state = state.copyWith(locked: false);
  void lock() {
    if (state.lockEnabled) state = state.copyWith(locked: true);
  }

  void onPaused() => _pausedAt = DateTime.now();

  void onResumed() {
    final at = _pausedAt;
    _pausedAt = null;
    if (at == null || !state.lockEnabled) return;
    if (DateTime.now().difference(at).inSeconds >= state.autoLockSeconds) {
      lock();
    }
  }

  /// Forgotten-PIN recovery: there is no remote reset, so this erases ALL
  /// local data (database rows, PIN, preferences) and restarts onboarding.
  Future<void> eraseEverything() async {
    final db = ref.read(appDatabaseProvider);
    await db.transaction(() async {
      for (final t in db.allTables.toList().reversed) {
        await db.delete(t).go();
      }
    });
    await db.seedDefaultCategories();
    // Written after the wipe, so the log starts with this event.
    await _event('reset_all_data');
    await ref.read(pinServiceProvider).clear();
    await ref.read(credentialServiceProvider).clear();
    final p = ref.read(sharedPreferencesProvider);
    for (final k in [_kOnboarding, _kProfile, _kLock, _kBio, _kAuto]) {
      await p.remove(k);
    }
    state = const SessionState(splashDone: true);
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);
