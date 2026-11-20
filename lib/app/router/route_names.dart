class RouteNames {
  const RouteNames._();
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const profileSetup = '/profile-setup';
  static const signIn = '/sign-in';
  static const lock = '/lock';
  static const pinSetup = '/pin-setup';

  /// The one-time "activate your PIN" step after the first sign-in.
  static const pinSetupFirstRun = '/pin-setup?onboarding=1';
  static const security = '/security';
  static const home = '/home';
  static const transactions = '/transactions';
  static const budgets = '/budgets';
  static const goals = '/goals';
  static const more = '/more';
}
