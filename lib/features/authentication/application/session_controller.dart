import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/security/secret_store.dart';
import '../data/biometric_service.dart';
import '../domain/credential_service.dart';
import '../domain/pin_service.dart';

final secretStoreProvider = Provider<SecretStore>(
  (_) => const PlatformSecretStore(),
);
final biometricServiceProvider = Provider((_) => BiometricService());
final pinServiceProvider = Provider(
  (ref) => PinService(
    ref.watch(secretStoreProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);
final credentialServiceProvider = Provider(
  (ref) => CredentialService(
    ref.watch(secretStoreProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);

class SessionState {
  const SessionState({
    this.splashDone = false,
    this.onboardingDone = false,
    this.profileDone = false,
    this.signedIn = false,
    this.pinPromptDone = false,
    this.lockEnabled = false,
    this.biometricsEnabled = false,
    this.autoLockSeconds = 60,
    this.locked = false,
  });
  final bool splashDone;
  final bool onboardingDone;
  final bool profileDone;

  /// Whether the user has signed in with their email and password. It is
  /// false right after the profile is created, and again after logging out.
  final bool signedIn;

  /// Whether the one-time "activate a PIN" step has been answered (set up or
  /// skipped).
  final bool pinPromptDone;
  final bool lockEnabled;
  final bool biometricsEnabled;

  /// Seconds in background before locking; 0 = lock immediately.
  final int autoLockSeconds;
  final bool locked;

  SessionState copyWith({
    bool? splashDone,
    bool? onboardingDone,
    bool? profileDone,
    bool? signedIn,
    bool? pinPromptDone,
    bool? lockEnabled,
    bool? biometricsEnabled,
    int? autoLockSeconds,
    bool? locked,
  }) => SessionState(
    splashDone: splashDone ?? this.splashDone,
    onboardingDone: onboardingDone ?? this.onboardingDone,
    profileDone: profileDone ?? this.profileDone,
    signedIn: signedIn ?? this.signedIn,
    pinPromptDone: pinPromptDone ?? this.pinPromptDone,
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
  static const _kSignedIn = 'signed_in';
  static const _kPinPrompt = 'pin_prompt_done';
  static const _kLock = 'lock_enabled';
  static const _kBio = 'biometrics_enabled';
  static const _kAuto = 'auto_lock_seconds';

  DateTime? _pausedAt;

  @override
  SessionState build() {
    final p = ref.watch(sharedPreferencesProvider);
    final lock = p.getBool(_kLock) ?? false;
    final profile = p.getBool(_kProfile) ?? false;
    return SessionState(
      onboardingDone: p.getBool(_kOnboarding) ?? false,
      profileDone: profile,
      // Profiles created before sign-in existed have neither flag stored.
      // They land on the sign-in page, which lets them create the missing
      // email + password, and are then offered the PIN step.
      signedIn: p.getBool(_kSignedIn) ?? false,
      pinPromptDone: p.getBool(_kPinPrompt) ?? false,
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

  /// Profile created: the user must now sign in with the new credentials,
  /// then is offered the one-time PIN activation.
  Future<void> completeProfile() async {
    final p = ref.read(sharedPreferencesProvider);
    await p.setBool(_kProfile, true);
    await p.setBool(_kSignedIn, false);
    await p.setBool(_kPinPrompt, false);
    state = state.copyWith(
      profileDone: true,
      signedIn: false,
      pinPromptDone: false,
    );
  }

  /// Email and password were verified by the sign-in screen.
  Future<void> signIn() async {
    await ref.read(sharedPreferencesProvider).setBool(_kSignedIn, true);
    state = state.copyWith(signedIn: true, locked: false);
  }

  /// Back to the sign-in page. Data stays on the device.
  Future<void> signOut() async {
    await ref.read(sharedPreferencesProvider).setBool(_kSignedIn, false);
    state = state.copyWith(signedIn: false, locked: false);
  }

  /// The PIN activation step was answered (PIN created, or skipped).
  Future<void> finishPinPrompt() async {
    await ref.read(sharedPreferencesProvider).setBool(_kPinPrompt, true);
    state = state.copyWith(pinPromptDone: true);
  }

  /// Called after a PIN has been stored via [PinService.setPin].
  Future<void> enableLock() async {
    await ref.read(sharedPreferencesProvider).setBool(_kLock, true);
    state = state.copyWith(lockEnabled: true);
  }

  Future<void> disableLock() async {
    final p = ref.read(sharedPreferencesProvider);
    await ref.read(pinServiceProvider).clear();
    await p.setBool(_kLock, false);
    await p.setBool(_kBio, false);
    state = state.copyWith(
      lockEnabled: false,
      biometricsEnabled: false,
      locked: false,
    );
  }

  Future<void> setBiometrics(bool on) async {
    await ref.read(sharedPreferencesProvider).setBool(_kBio, on);
    state = state.copyWith(biometricsEnabled: on);
  }

  Future<void> setAutoLockSeconds(int s) async {
    await ref.read(sharedPreferencesProvider).setInt(_kAuto, s);
    state = state.copyWith(autoLockSeconds: s);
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
    await ref.read(pinServiceProvider).clear();
    await ref.read(credentialServiceProvider).clear();
    final p = ref.read(sharedPreferencesProvider);
    for (final k in [
      _kOnboarding,
      _kProfile,
      _kSignedIn,
      _kPinPrompt,
      _kLock,
      _kBio,
      _kAuto,
    ]) {
      await p.remove(k);
    }
    state = const SessionState(splashDone: true);
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);
