import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bills/data/bill_repository.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../fixed_deposits/data/fd_repository.dart';
import '../../recurring_transactions/data/recurring_service.dart';
import '../../savings_goals/data/goal_repository.dart';
import '../../subscriptions/data/subscription_repository.dart';
import '../domain/calendar_events.dart';

/// All calendar events in [window]. Loading/error state follows the sources.
final calendarEventsProvider =
    Provider.family<AsyncValue<List<CalendarEvent>>, DateWindow>((ref, w) {
      final tx = ref.watch(flowProvider(w));
      final bills = ref.watch(billsProvider);
      final subs = ref.watch(subscriptionsProvider);
      final rules = ref.watch(recurringRulesProvider);
      final fds = ref.watch(fixedDepositsProvider);
      final goals = ref.watch(goalsProvider);
      final all = <AsyncValue<Object?>>[tx, bills, subs, rules, fds, goals];
      for (final a in all) {
        if (a.hasError) {
          return AsyncError(a.error!, a.stackTrace ?? StackTrace.current);
        }
      }
      if (all.any((a) => !a.hasValue)) return const AsyncLoading();
      return AsyncData(
        buildCalendarEvents(
          from: w.from,
          to: w.to,
          transactions: tx.value!,
          bills: bills.value!,
          subscriptions: subs.value!,
          rules: rules.value!,
          deposits: fds.value!,
          goals: goals.value!.map((g) => g.goal),
        ),
      );
    });

/// Upcoming bills, renewals and FD maturities for the dashboard (scheduled
/// items only, no past transactions).
final upcomingObligationsProvider = Provider<AsyncValue<List<CalendarEvent>>>((
  ref,
) {
  final from = startOfDay(DateTime.now());
  final to = endOfDay(from.add(const Duration(days: 14)));
  final bills = ref.watch(billsProvider);
  final subs = ref.watch(subscriptionsProvider);
  final fds = ref.watch(fixedDepositsProvider);
  for (final a in <AsyncValue<Object?>>[bills, subs, fds]) {
    if (a.hasError) {
      return AsyncError(a.error!, a.stackTrace ?? StackTrace.current);
    }
  }
  if (!bills.hasValue || !subs.hasValue || !fds.hasValue) {
    return const AsyncLoading();
  }
  // Include overdue bills too: they are the most urgent.
  final overdue = bills.value!
      .where(
        (b) => !b.isArchived && b.nextDue != null && b.nextDue!.isBefore(from),
      )
      .toList();
  final events = buildCalendarEvents(
    from: from,
    to: to,
    transactions: const [],
    bills: bills.value!,
    subscriptions: subs.value!,
    rules: const [],
    deposits: fds.value!,
    goals: const [],
  );
  final lateEvents = [
    for (final b in overdue)
      CalendarEvent(
        date: startOfDay(b.nextDue!),
        kind: CalendarKind.bill,
        title: '${b.name} (overdue)',
        amountMinor: b.amountMinor,
        currencyCode: b.currencyCode,
        route: '/bills/${b.id}',
        projected: true,
      ),
  ];
  return AsyncData([...lateEvents, ...events]);
});
