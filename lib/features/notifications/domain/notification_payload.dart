import 'dart:convert';

/// What a system notification carries so a tap can open the right screen and
/// mark the matching in-app entry as read.
class NotificationPayload {
  const NotificationPayload({required this.route, this.key});

  /// App route to open, for example `/bills/abc`.
  final String route;

  /// Dedupe key of the in-app notification this one belongs to.
  final String? key;

  String encode() =>
      jsonEncode({'v': 1, 'r': route, if (key != null) 'k': key});

  /// Parses a payload. Accepts the current JSON form and the bare route
  /// string older versions scheduled. Returns null for anything that is not a
  /// route the app knows how to open, so a damaged or foreign payload can
  /// never navigate somewhere unexpected.
  static NotificationPayload? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    String? route;
    String? key;
    if (raw.startsWith('{')) {
      try {
        final m = jsonDecode(raw);
        if (m is! Map) return null;
        route = m['r'] is String ? m['r'] as String : null;
        key = m['k'] is String ? m['k'] as String : null;
      } catch (_) {
        return null;
      }
    } else {
      route = raw;
    }
    if (route == null || NotificationTarget.parse(route) == null) return null;
    return NotificationPayload(route: route, key: key);
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationPayload && other.route == route && other.key == key;

  @override
  int get hashCode => Object.hash(route, key);
}

/// The kinds of record a notification can point at.
enum TargetKind { bill, subscription, fixedDeposit, goal, budget, none }

/// A notification route split into what it opens and which record (if any).
class NotificationTarget {
  const NotificationTarget(this.kind, this.id);
  final TargetKind kind;

  /// Record id for item routes, null for list/report screens.
  final String? id;

  bool get isItem => id != null;

  static const _itemPrefixes = {
    '/bills/': TargetKind.bill,
    '/subscriptions/': TargetKind.subscription,
    '/fixed-deposits/': TargetKind.fixedDeposit,
    '/goals/': TargetKind.goal,
    '/budgets/': TargetKind.budget,
  };

  /// Screens without a record: always openable.
  static const _plain = {'/recurring', '/reports/weekly', '/notifications'};

  /// Null when [route] is not one the notification system may open.
  static NotificationTarget? parse(String route) {
    if (_plain.contains(route)) {
      return const NotificationTarget(TargetKind.none, null);
    }
    for (final e in _itemPrefixes.entries) {
      if (route.startsWith(e.key)) {
        final id = route.substring(e.key.length);
        // An id is one path segment of the characters the app generates.
        if (RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
          return NotificationTarget(e.value, id);
        }
        return null;
      }
    }
    return null;
  }
}
