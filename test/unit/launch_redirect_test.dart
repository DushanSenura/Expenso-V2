import 'package:expenso_v2/app/router/app_router.dart';
import 'package:expenso_v2/app/router/route_names.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new user: splash, onboarding, profile, sign in, PIN, home', () {
    var s = const SessionState();
    expect(launchRedirect(s, RouteNames.home), RouteNames.splash);
    s = s.copyWith(splashDone: true);
    expect(launchRedirect(s, RouteNames.splash), RouteNames.onboarding);
    s = s.copyWith(onboardingDone: true);
    expect(launchRedirect(s, RouteNames.onboarding), RouteNames.profileSetup);
    s = s.copyWith(profileDone: true);
    expect(launchRedirect(s, RouteNames.profileSetup), RouteNames.signIn);
    expect(launchRedirect(s, RouteNames.home), RouteNames.signIn);
    expect(launchRedirect(s, RouteNames.signIn), isNull);
    s = s.copyWith(signedIn: true);
    expect(launchRedirect(s, RouteNames.signIn), RouteNames.pinSetupFirstRun);
    expect(launchRedirect(s, RouteNames.pinSetup), isNull);
    s = s.copyWith(pinPromptDone: true);
    expect(launchRedirect(s, RouteNames.signIn), RouteNames.home);
  });

  test('logging out returns to sign in even with a PIN', () {
    const s = SessionState(
      splashDone: true,
      onboardingDone: true,
      profileDone: true,
      pinPromptDone: true,
      lockEnabled: true,
    );
    expect(launchRedirect(s, RouteNames.home), RouteNames.signIn);
  });

  test('locked session can only reach the lock screen', () {
    const s = SessionState(
      splashDone: true,
      onboardingDone: true,
      profileDone: true,
      signedIn: true,
      pinPromptDone: true,
      lockEnabled: true,
      locked: true,
    );
    expect(launchRedirect(s, RouteNames.home), RouteNames.lock);
    expect(launchRedirect(s, RouteNames.transactions), RouteNames.lock);
    expect(
      launchRedirect(s.copyWith(locked: false), RouteNames.lock),
      RouteNames.home,
    );
  });
}
