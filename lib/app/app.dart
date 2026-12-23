import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/authentication/application/session_controller.dart';
import '../features/settings/application/accessibility_controller.dart';
import 'adaptive_frame.dart';
import '../features/notifications/application/notification_navigation.dart';
import '../features/notifications/data/notification_gateway.dart';
import '../features/notifications/domain/notification_payload.dart';
import '../features/notifications/data/notification_service.dart';
import '../features/settings/application/date_style_controller.dart';
import '../features/settings/application/screen_protection.dart';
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
    _taps = ref.read(notificationGatewayProvider).taps.listen((raw) {
      final p = NotificationPayload.decode(raw);
      if (p == null) return;
      // Kept until the app is unlocked and ready; see PendingNotification.
      ref.read(pendingNotificationProvider.notifier).offer(p);
    });
    // Keep OS reminders in step with data changes while the app is open.
    ref.read(notificationAutoSyncProvider);
    // Apply the screenshot / app-switcher privacy choice from the first frame.
    unawaited(ref.read(screenProtectionProvider.notifier).apply());
  }

  /// Date formatting reads a global style, so after it changes every screen
  /// already on the navigation stack has to be rebuilt, not just the top one.
  void _rebuildEverything() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.rootElement?.visitChildren(mark);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Opens a remembered notification once the app is unlocked and ready.
  void _deliverPending() {
    if (!canOpenNotifications(ref.read(sessionProvider))) return;
    final p = ref.read(pendingNotificationProvider.notifier).take();
    if (p == null) return;
    // After the frame, so a redirect triggered by unlocking has finished.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        openNotificationPayload(
          service: ref.read(notificationServiceProvider),
          router: ref.read(appRouterProvider),
          payload: p,
          sync: () async {
            await ref.read(notificationSyncProvider)();
          },
        ),
      );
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
    ref.listen(sessionProvider, (_, _) => _deliverPending());
    ref.listen(pendingNotificationProvider, (_, n) {
      if (n != null) _deliverPending();
    });
    // Read at startup so the stored date style is applied before any screen.
    ref.watch(dateStyleProvider);
    ref.listen(dateStyleProvider, (prev, _) {
      if (prev != null) _rebuildEverything();
    });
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
