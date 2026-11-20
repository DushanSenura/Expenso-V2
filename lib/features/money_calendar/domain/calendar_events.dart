import '../../../core/database/app_database.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart';

enum CalendarKind {
  income('Income'),
  expense('Expense'),
  bill('Bill'),
  subscription('Subscription'),
  recurring('Recurring'),
  fdMaturity('FD maturity'),
  goalDeadline('Goal deadline');

  const CalendarKind(this.label);
  final String label;
}

class CalendarEvent {
  const CalendarEvent({
    required this.date,
    required this.kind,
    required this.title,
    this.amountMinor,
    this.currencyCode,
    this.route,
    this.projected = false,
  });

  final DateTime date;
  final CalendarKind kind;
  final String title;
  final int? amountMinor;
  final String? currencyCode;

  /// In-app route to open the underlying record.
  final String? route;

  /// True for upcoming scheduled items; false for things that happened.
  final bool projected;
}

DateTime _day(DateTime d) => startOfDay(d);

/// Merges actual transactions with scheduled obligations that fall in
/// [from]..[to], sorted by date. Scheduled items are marked `projected`.
List<CalendarEvent> buildCalendarEvents({
  required DateTime from,
  required DateTime to,
  required Iterable<Transaction> transactions,
  required Iterable<Bill> bills,
  required Iterable<Subscription> subscriptions,
  required Iterable<RecurringRule> rules,
  required Iterable<FixedDeposit> deposits,
  required Iterable<SavingsGoal> goals,
}) {
  final out = <CalendarEvent>[];
  bool inRange(DateTime d) => !d.isBefore(from) && !d.isAfter(to);

  for (final t in transactions) {
    if (t.type == 'transfer' || !inRange(t.occurredAt)) continue;
    out.add(
      CalendarEvent(
        date: _day(t.occurredAt),
        kind: t.type == 'income' ? CalendarKind.income : CalendarKind.expense,
        title:
            t.merchant ??
            t.description ??
            (t.type == 'income' ? 'Income' : 'Expense'),
        amountMinor: t.amountMinor,
        currencyCode: t.currencyCode,
        route: '/transactions/${t.id}',
      ),
    );
  }

  for (final b in bills.where((b) => !b.isArchived && b.nextDue != null)) {
    final f = b.recurrence == 'none' ? null : Frequency.parse(b.recurrence);
    final dates = f == null
        ? [b.nextDue!].where(inRange).toList()
        : occurrencesBetween(
            b.nextDue!,
            f,
            from,
            to,
            customDays: b.customDays ?? 1,
            anchorDay: b.anchorDay,
          );
    for (final d in dates) {
      out.add(
        CalendarEvent(
          date: _day(d),
          kind: CalendarKind.bill,
          title: b.name,
          amountMinor: b.amountMinor,
          currencyCode: b.currencyCode,
          route: '/bills/${b.id}',
          projected: true,
        ),
      );
    }
  }

  for (final s in subscriptions.where((s) => s.isActive)) {
    for (final d in occurrencesBetween(
      s.nextRenewal,
      Frequency.parse(s.cycle),
      from,
      to,
      customDays: s.customDays ?? 1,
      anchorDay: s.anchorDay,
    )) {
      out.add(
        CalendarEvent(
          date: _day(d),
          kind: CalendarKind.subscription,
          title: s.name,
          amountMinor: s.amountMinor,
          currencyCode: s.currencyCode,
          route: '/subscriptions/${s.id}',
          projected: true,
        ),
      );
    }
  }

  for (final r in rules.where((r) => !r.isPaused)) {
    for (final d in occurrencesBetween(
      r.nextDue,
      Frequency.parse(r.frequency),
      from,
      to,
      customDays: r.customDays ?? 1,
      anchorDay: r.startDate.day,
      until: r.endDate,
    )) {
      out.add(
        CalendarEvent(
          date: _day(d),
          kind: CalendarKind.recurring,
          title: r.name,
          amountMinor: r.amountMinor,
          currencyCode: r.currencyCode,
          route: '/recurring/${r.id}',
          projected: true,
        ),
      );
    }
  }

  for (final f in deposits.where(
    (f) => f.status == 'active' && inRange(f.maturityDate),
  )) {
    out.add(
      CalendarEvent(
        date: _day(f.maturityDate),
        kind: CalendarKind.fdMaturity,
        title: '${f.institution} FD matures',
        amountMinor: f.principalMinor,
        currencyCode: f.currencyCode,
        route: '/fixed-deposits/${f.id}',
        projected: true,
      ),
    );
  }

  for (final g in goals.where(
    (g) => !g.isArchived && g.deadline != null && inRange(g.deadline!),
  )) {
    out.add(
      CalendarEvent(
        date: _day(g.deadline!),
        kind: CalendarKind.goalDeadline,
        title: '${g.name} deadline',
        amountMinor: g.targetMinor,
        currencyCode: g.currencyCode,
        route: '/goals/${g.id}',
        projected: true,
      ),
    );
  }

  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}
