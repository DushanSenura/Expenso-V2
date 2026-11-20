import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/bills/domain/bill_status.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/money_calendar/domain/calendar_events.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/subscriptions/domain/subscription_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

Subscription sub(
  String id,
  int amt,
  String cycle,
  DateTime next, {
  String code = 'LKR',
  bool active = true,
  int? days,
}) => Subscription(
  id: id,
  name: id,
  amountMinor: amt,
  currencyCode: code,
  cycle: cycle,
  customDays: days,
  anchorDay: next.day,
  nextRenewal: next,
  reminderDays: 3,
  isActive: active,
  createdAt: next,
  updatedAt: next,
);

void main() {
  group('recurrence', () {
    test('month-end anchoring never drifts', () {
      var d = DateTime(2026, 1, 31);
      final seen = <DateTime>[];
      for (var i = 0; i < 4; i++) {
        d = nextOccurrence(d, Frequency.monthly, anchorDay: 31);
        seen.add(d);
      }
      expect(seen, [
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
        DateTime(2026, 4, 30),
        DateTime(2026, 5, 31),
      ]);
    });
    test('leap-day yearly and other frequencies', () {
      expect(
        nextOccurrence(DateTime(2024, 2, 29), Frequency.yearly, anchorDay: 29),
        DateTime(2025, 2, 28),
      );
      expect(
        nextOccurrence(DateTime(2026, 3, 1), Frequency.weekly),
        DateTime(2026, 3, 8),
      );
      expect(
        nextOccurrence(DateTime(2026, 12, 31), Frequency.daily),
        DateTime(2027, 1, 1),
      );
      expect(
        nextOccurrence(DateTime(2026, 11, 15), Frequency.quarterly),
        DateTime(2027, 2, 15),
      );
      expect(
        nextOccurrence(DateTime(2026, 3, 1), Frequency.custom, customDays: 10),
        DateTime(2026, 3, 11),
      );
    });
    test('occurrencesBetween respects range, until and limit', () {
      final r = occurrencesBetween(
        DateTime(2026, 1, 15),
        Frequency.monthly,
        DateTime(2026, 3, 1),
        DateTime(2026, 6, 30),
      );
      expect(r, [
        DateTime(2026, 3, 15),
        DateTime(2026, 4, 15),
        DateTime(2026, 5, 15),
        DateTime(2026, 6, 15),
      ]);
      final capped = occurrencesBetween(
        DateTime(2026, 1, 15),
        Frequency.monthly,
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
        until: DateTime(2026, 3, 20),
      );
      expect(capped.length, 3);
      expect(
        occurrencesBetween(
          DateTime(2026, 1, 1),
          Frequency.daily,
          DateTime(2026, 1, 1),
          DateTime(2026, 12, 31),
          limit: 5,
        ).length,
        5,
      );
    });
    test('cost equivalents', () {
      expect(monthlyEquivalent(1200, Frequency.yearly), 100);
      expect(monthlyEquivalent(3000, Frequency.quarterly), 1000);
      expect(monthlyEquivalent(1200, Frequency.weekly), 5200);
      expect(monthlyEquivalent(1000, Frequency.monthly), 1000);
      expect(annualEquivalent(1000, Frequency.monthly), 12000);
      expect(annualEquivalent(500, Frequency.quarterly), 2000);
      expect(daysBetween(DateTime(2026, 3, 1, 23), DateTime(2026, 3, 3, 1)), 2);
    });
  });

  group('bill status', () {
    final now = DateTime(2026, 3, 10, 15);
    test('statuses', () {
      expect(
        billStatus(nextDue: null, reminderDays: 3, now: now),
        BillStatus.paid,
      );
      expect(
        billStatus(nextDue: DateTime(2026, 3, 9), reminderDays: 3, now: now),
        BillStatus.overdue,
      );
      expect(
        billStatus(nextDue: DateTime(2026, 3, 10), reminderDays: 3, now: now),
        BillStatus.dueSoon,
      );
      expect(
        billStatus(nextDue: DateTime(2026, 3, 13), reminderDays: 3, now: now),
        BillStatus.dueSoon,
      );
      expect(
        billStatus(nextDue: DateTime(2026, 3, 14), reminderDays: 3, now: now),
        BillStatus.upcoming,
      );
    });
  });

  group('fixed deposits', () {
    test('simple interest', () {
      // 1,000,000.00 at 8% for 365 days = 80,000.00
      expect(
        estimateInterest(
          principalMinor: 100000000,
          rateBp: 800,
          days: 365,
          method: InterestMethod.simple,
        ),
        8000000,
      );
      expect(
        estimateInterest(
          principalMinor: 100000000,
          rateBp: 800,
          days: 0,
          method: InterestMethod.simple,
        ),
        0,
      );
    });
    test('compound beats simple and more frequent compounding earns more', () {
      int c(Compounding k) => estimateInterest(
        principalMinor: 100000000,
        rateBp: 800,
        days: 730,
        method: InterestMethod.compound,
        compounding: k,
      );
      final simple = estimateInterest(
        principalMinor: 100000000,
        rateBp: 800,
        days: 730,
        method: InterestMethod.simple,
      );
      expect(c(Compounding.annual), greaterThan(simple));
      expect(c(Compounding.monthly), greaterThan(c(Compounding.annual)));
      // 2 years annual: 1,000,000 x (1.08^2 - 1) = 166,400.00
      expect(c(Compounding.annual), 16640000);
    });
    test('quote, accrual and phases', () {
      final q = quoteFor(
        principalMinor: 100000000,
        rateBp: 800,
        start: DateTime(2026, 1, 1),
        end: DateTime(2027, 1, 1),
        method: InterestMethod.simple,
      );
      expect(q.days, 365);
      expect(q.maturity, 108000000);
      final half = accruedInterest(
        principalMinor: 100000000,
        rateBp: 800,
        start: DateTime(2026, 1, 1),
        maturity: DateTime(2027, 1, 1),
        now: DateTime(2026, 7, 2),
        method: InterestMethod.simple,
      );
      expect(half, inInclusiveRange(3900000, 4100000));
      final capped = accruedInterest(
        principalMinor: 100000000,
        rateBp: 800,
        start: DateTime(2026, 1, 1),
        maturity: DateTime(2027, 1, 1),
        now: DateTime(2030, 1, 1),
        method: InterestMethod.simple,
      );
      expect(capped, 8000000);
      final now = DateTime(2026, 6, 1);
      expect(
        phaseOf(status: 'active', maturity: DateTime(2026, 7, 1), now: now),
        FdPhase.active,
      );
      expect(
        phaseOf(status: 'active', maturity: DateTime(2026, 6, 1), now: now),
        FdPhase.matured,
      );
      expect(
        phaseOf(status: 'closed', maturity: DateTime(2027, 1, 1), now: now),
        FdPhase.closed,
      );
    });
  });

  group('subscription analytics', () {
    final now = DateTime(2026, 3, 1);
    test('totals use primary currency only and skip cancelled', () {
      final s = summarize(
        [
          sub('a', 1000, 'monthly', DateTime(2026, 3, 5)),
          sub('b', 12000, 'yearly', DateTime(2026, 9, 1)),
          sub('c', 500, 'monthly', DateTime(2026, 3, 2), code: 'USD'),
          sub('d', 9999, 'monthly', DateTime(2026, 3, 3), active: false),
        ],
        'LKR',
        now,
      );
      expect(s.activeCount, 3);
      expect(s.monthlyMinor, 2000); // 1000 + 12000/12
      expect(s.annualMinor, 24000);
      expect(s.excludedCount, 1);
      expect(s.topByCost.map((e) => e.id), ['a', 'b']);
      expect(s.upcoming.map((e) => e.id), [
        'c',
        'a',
      ]); // within 30 days, soonest first
    });
  });

  group('calendar events', () {
    final from = DateTime(2026, 3, 1);
    final to = DateTime(2026, 3, 31, 23, 59, 59);
    final t0 = DateTime(2026, 1, 1);
    test('merges actual and scheduled items', () {
      final events = buildCalendarEvents(
        from: from,
        to: to,
        transactions: [
          Transaction(
            id: 't1',
            type: 'expense',
            amountMinor: 500,
            currencyCode: 'LKR',
            accountId: 'a',
            merchant: 'Keells',
            occurredAt: DateTime(2026, 3, 4, 10),
            createdAt: t0,
            updatedAt: t0,
          ),
          Transaction(
            id: 't2',
            type: 'transfer',
            amountMinor: 900,
            currencyCode: 'LKR',
            accountId: 'a',
            occurredAt: DateTime(2026, 3, 4),
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        bills: [
          Bill(
            id: 'b1',
            name: 'Power',
            amountMinor: 3000,
            currencyCode: 'LKR',
            recurrence: 'monthly',
            anchorDay: 15,
            nextDue: DateTime(2026, 3, 15),
            reminderDays: 3,
            isArchived: false,
            createdAt: t0,
            updatedAt: t0,
          ),
          Bill(
            id: 'b2',
            name: 'Paid once',
            amountMinor: 1,
            currencyCode: 'LKR',
            recurrence: 'none',
            anchorDay: 1,
            nextDue: null,
            reminderDays: 3,
            isArchived: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        subscriptions: [sub('Netflix', 1500, 'weekly', DateTime(2026, 3, 3))],
        rules: [
          RecurringRule(
            id: 'r1',
            name: 'Salary',
            type: 'income',
            amountMinor: 100000,
            currencyCode: 'LKR',
            accountId: 'a',
            categoryId: 'c',
            frequency: 'monthly',
            startDate: DateTime(2026, 1, 25),
            nextDue: DateTime(2026, 3, 25),
            autoPost: true,
            isPaused: false,
            createdAt: t0,
            updatedAt: t0,
          ),
          RecurringRule(
            id: 'r2',
            name: 'Paused',
            type: 'expense',
            amountMinor: 1,
            currencyCode: 'LKR',
            accountId: 'a',
            categoryId: 'c',
            frequency: 'daily',
            startDate: t0,
            nextDue: DateTime(2026, 3, 1),
            autoPost: true,
            isPaused: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        deposits: [
          FixedDeposit(
            id: 'f1',
            institution: 'HNB',
            principalMinor: 1000000,
            currencyCode: 'LKR',
            rateBp: 800,
            startDate: t0,
            maturityDate: DateTime(2026, 3, 20),
            method: 'simple',
            compounding: 'annual',
            payout: 'atMaturity',
            reminderDays: 7,
            status: 'active',
            createdAt: t0,
            updatedAt: t0,
          ),
          FixedDeposit(
            id: 'f2',
            institution: 'Closed',
            principalMinor: 1,
            currencyCode: 'LKR',
            rateBp: 800,
            startDate: t0,
            maturityDate: DateTime(2026, 3, 21),
            method: 'simple',
            compounding: 'annual',
            payout: 'atMaturity',
            reminderDays: 7,
            status: 'closed',
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        goals: [
          SavingsGoal(
            id: 'g1',
            name: 'Trip',
            targetMinor: 5,
            currencyCode: 'LKR',
            deadline: DateTime(2026, 3, 28),
            iconKey: 'other',
            isArchived: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
      );
      final kinds = events.map((e) => e.kind).toList();
      expect(
        kinds.where((k) => k == CalendarKind.expense).length,
        1,
      ); // transfer excluded
      expect(
        kinds.where((k) => k == CalendarKind.bill).length,
        1,
      ); // paid one-off excluded
      expect(
        kinds.where((k) => k == CalendarKind.subscription).length,
        5,
      ); // weekly: 3,10,17,24,31
      expect(
        kinds.where((k) => k == CalendarKind.recurring).length,
        1,
      ); // paused excluded
      expect(
        kinds.where((k) => k == CalendarKind.fdMaturity).length,
        1,
      ); // closed excluded
      expect(kinds.where((k) => k == CalendarKind.goalDeadline).length, 1);
      expect(events.first.kind, CalendarKind.subscription); // Mar 3 comes first
      expect(
        events.where((e) => !e.projected).length,
        1,
      ); // only the real expense
      for (var i = 1; i < events.length; i++) {
        expect(events[i].date.isBefore(events[i - 1].date), isFalse);
      }
      expect(startOfDay(events.first.date), events.first.date);
    });
  });
}
