import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/application/session_controller.dart';
import '../data/notification_service.dart';
import '../domain/notification_payload.dart';

/// Holds a tapped notification until the app can act on it: the user is past
/// the splash, onboarding and profile set-up, and has unlocked the app. A tap
/// on a locked app is therefore remembered, never dropped and never able to
/// bypass the PIN.
class PendingNotificationController extends Notifier<NotificationPayload?> {
  NotificationPayload? _last;
  DateTime? _lastAt;

  @override
  NotificationPayload? build() => null;

  /// Remembers [p]. The same notification reported twice within seconds (the
  /// OS can report a launch tap both ways) is only kept once.
  void offer(NotificationPayload p, {DateTime? now}) {
    final t = now ?? DateTime.now();
    if (_last == p &&
        _lastAt != null &&
        t.difference(_lastAt!) < const Duration(seconds: 10)) {
      return;
    }
    _last = p;
    _lastAt = t;
    state = p;
  }

  NotificationPayload? take() {
    final p = state;
    state = null;
    return p;
  }
}

final pendingNotificationProvider =
    NotifierProvider<PendingNotificationController, NotificationPayload?>(
      PendingNotificationController.new,
    );

/// True once taps may be acted on (see [PendingNotificationController]).
bool canOpenNotifications(SessionState s) =>
    s.splashDone && s.onboardingDone && s.profileDone && !s.locked;

/// Opens the screen a notification is about, then marks its in-app entry read.
/// If the record is gone, the notification centre opens with a notice.
Future<void> openNotificationPayload({
  required NotificationService service,
  required GoRouter router,
  required NotificationPayload payload,
  Future<void> Function()? sync,
}) async {
  final r = await service.resolve(payload.route);
  unawaited(router.push(r.missing ? '/notifications?missing=1' : r.route));
  final key = payload.key;
  if (key == null) return;
  try {
    // A reminder that fired while the app was closed has no in-app entry
    // until the next sync creates it.
    await sync?.call();
    await service.markReadByKey(key);
  } catch (_) {}
}
