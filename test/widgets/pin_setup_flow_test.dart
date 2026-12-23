import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/router/route_names.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/authentication/presentation/pin_setup_screen.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('confirming the PIN during onboarding opens Home', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final sp = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: '${RouteNames.pinSetup}?onboarding=1',
      routes: [
        GoRoute(
          path: RouteNames.pinSetup,
          builder: (_, _) => const PinSetupScreen(fromOnboarding: true),
        ),
        GoRoute(
          path: RouteNames.home,
          builder: (_, _) => const Scaffold(body: Text('HOME PAGE')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(sp),
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
          pinHasherProvider.overrideWithValue(const PinHasher(iterations: 10)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );

    Future<void> enter() async {
      for (final d in '123456'.split('')) {
        await tester.tap(find.text(d));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await enter();
    expect(find.text('Confirm your PIN'), findsOneWidget);
    await enter();
    expect(find.text('HOME PAGE'), findsOneWidget);
    expect(find.text('Confirm your PIN'), findsNothing);
  });
}
