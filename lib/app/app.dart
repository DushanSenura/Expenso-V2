import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/authentication/application/session_controller.dart';
import '../features/settings/application/accessibility_controller.dart';
import 'adaptive_frame.dart';
import '../features/notifications/data/notification_gateway.dart';
import '../features/notifications/data/notification_service.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

class ExpensoApp extends ConsumerStatefulWidget {
  const ExpensoApp({super.key});
  @override
  ConsumerState<ExpensoApp> createState() => _ExpensoAppState();
}

class _ExpensoAppState extends ConsumerState<ExpensoApp>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Open the right screen when a system notification is tapped.
    _taps = ref.read(notificationGatewayProvider).taps.listen((route) {
      if (ref.read(sessionProvider).locked) return; // unlock first
      ref.read(appRouterProvider).push(route);
    });
  }

  @override
  void dispose() {
    _taps?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final s = ref.read(sessionProvider.notifier);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      s.onPaused();
    } else if (state == AppLifecycleState.resumed) {
      s.onResumed();
      // Bring reminders up to date (idempotent); never block or crash the UI.
      unawaited(
        ref
            .read(notificationSyncProvider)()
            .then((_) {})
            .catchError((Object _) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final a11y = ref.watch(accessibilityProvider);
    return MaterialApp.router(
      title: 'Expenso V2',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      builder: (context, child) =>
          AdaptiveFrame(prefs: a11y, child: child ?? const SizedBox.shrink()),
    );
  }
}
