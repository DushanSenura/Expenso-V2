import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/analytics/domain/analytics_calculations.dart';
import 'package:expenso_v2/features/analytics/domain/net_worth.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/financial_insights/domain/cash_forecast.dart';
import 'package:expenso_v2/features/financial_insights/domain/financial_health.dart';
import 'package:expenso_v2/features/financial_insights/domain/insights_engine.dart';
import 'package:expenso_v2/features/financial_insights/domain/weekly_review.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2025, 1, 1);

Transaction tx(
  String id,
  String type,
  int amt,
  DateTime at, {
  String? merchant,
  String? cat,
  String account = 'a',
  String? to,
  int? toAmt,
}) => Transaction(
  id: id,
  type: type,
  amountMinor: amt,
  currencyCode: 'LKR',
  accountId: account,
  toAccountId: to,
  toAmountMinor: toAmt,
  categoryId: cat,
  merchant: merchant,
  occurredAt: at,
  createdAt: at,
  updatedAt: at,
);

Account acct(
  String id,
  int opening, {
  bool liability = false,
  bool include = true,
  String code = 'LKR',
  DateTime? created,
}) => Account(
  id: id,
  name: id,
  type: 'bank',
  currencyCode: code,
  openingBalanceMinor: opening,
  isLiability: liability,
  includeInTotals: include,
  isArchived: false,
  sortOrder: 0,
  createdAt: created ?? t0,
  updatedAt: t0,
);

FixedDeposit fd(int principal, DateTime start, {DateTime? closed}) =>
    FixedDeposit(
      id: 'f',
      institution: 'B',
      principalMinor: principal,
      currencyCode: 'LKR',
      rateBp: 800,
      startDate: start,
      maturityDate: start.add(const Duration(days: 365)),
      method: 'simple',
      compounding: 'annual',
      payout: 'atMaturity',
      reminderDays: 7,
      status: closed == null ? 'active' : 'closed',
      closedAt: closed,
      createdAt: t0,
      updatedAt: t0,
    );

void main() {
  final now = DateTime(2026, 3, 20, 12);

  group('period summary', () {
    test('totals, savings rate and average daily spend', () {
      final s = summarizePeriod(
        [
          tx('1', 'income', 100000, DateTime(2026, 3, 2)),
          tx('2', 'expense', 30000, DateTime(2026, 3, 5)),
          tx('3', 'transfer', 999, DateTime(2026, 3, 6)),
        ],
        DateTime(2026, 3, 1),
        DateTime(2026, 3, 31, 23, 59),
        now: now,
      );
      expect(s.income, 100000);
      expect(s.expense, 30000);
      expect(s.savingsRate, 0.7);
      expect(s.days, 20); // only days that have happened
      expect(s.avgDailySpend, 1500);
      expect(s.count, 2);
      expect(
        summarizePeriod(
          [],
          DateTime(2026, 3, 1),
          DateTime(2026, 3, 31),
          now: now,
        ).savingsRate,
        isNull,
      );
    });
  });

  group('merchants, weekday split, spikes', () {
    test('merchant totals merge case and ignore blanks/income', () {
      final m = merchantTotals([
        tx('1', 'expense', 500, now, merchant: 'Keells'),
        tx('2', 'expense', 700, now, merchant: 'keells '),
        tx('3', 'expense', 900, now, merchant: 'Uber'),
        tx('4', 'expense', 100, now),
        tx('5', 'income', 5000, now, merchant: 'Boss'),
      ]);
      expect(m.map((e) => (e.name, e.total, e.count)).toList(), [
        ('Keells', 1200, 2),
        ('Uber', 900, 1),
      ]);
    });
    test('weekday vs weekend uses per-day averages', () {
      // Mar 2026: 2nd is Monday. Window Mon Mar 2 .. Sun Mar 8 => 5 weekdays, 2 weekend days.
      final r = weekdayWeekend(
        [
          tx('1', 'expense', 5000, DateTime(2026, 3, 3)),
          tx('2', 'expense', 4000, DateTime(2026, 3, 7)),
          tx('3', 'expense', 2000, DateTime(2026, 3, 8)),
        ],
        DateTime(2026, 3, 2),
        DateTime(2026, 3, 8, 23, 59),
        now: now,
      );
      expect(r.weekdayDays, 5);
      expect(r.weekendDays, 2);
      expect(r.weekdayAvg, 1000);
      expect(r.weekendAvg, 3000);
    });
    test('spikes detect an outlier day and need enough history', () {
      final base = [
        for (var d = 1; d <= 20; d++)
          tx('n$d', 'expense', 1000, DateTime(2026, 3, d, 10)),
        tx('big', 'expense', 50000, DateTime(2026, 3, 10, 18)),
      ];
      final s = spendingSpikes(
        base,
        DateTime(2026, 3, 1),
        DateTime(2026, 3, 20, 23, 59),
        now: now,
      );
      expect(s.length, 1);
      expect(s.first.day, DateTime(2026, 3, 10));
      expect(
        spendingSpikes(
          base,
          DateTime(2026, 3, 1),
          DateTime(2026, 3, 5),
          now: now,
        ),
        isEmpty,
      );
      final flat = [
        for (var d = 1; d <= 20; d++)
          tx('f$d', 'expense', 1000, DateTime(2026, 3, d)),
      ];
      expect(
        spendingSpikes(
          flat,
          DateTime(2026, 3, 1),
          DateTime(2026, 3, 20, 23, 59),
          now: now,
        ),
        isEmpty,
      );
    });
    test('category comparison and monthly trend', () {
      final c = compareCategories(
        const [CategorySlice('a', 1500), CategorySlice('b', 100)],
        const [CategorySlice('a', 1000), CategorySlice('c', 400)],
      );
      expect(c.first.categoryId, 'a');
      expect(c.first.change, 0.5);
      expect(c.firstWhere((e) => e.categoryId == 'c').current, 0);
      expect(c.firstWhere((e) => e.categoryId == 'b').change, isNull);
      final trend = monthlyTrend(
        [
          tx('1', 'income', 100, DateTime(2026, 1, 5)),
          tx('2', 'expense', 40, DateTime(2026, 3, 5)),
        ],
        DateTime(2026, 1, 10),
        DateTime(2026, 3, 1),
      );
      expect(trend.length, 3);
      expect(trend[0].income, 100);
      expect(trend[1].net, 0);
      expect(trend[2].expense, 40);
    });
  });

  group('net worth', () {
    final accounts = [
      acct('a', 100000),
      acct('b', 0),
      acct('card', 0, liability: true),
      acct('hidden', 777, include: false),
    ];
    final txs = [
      tx('1', 'income', 50000, DateTime(2026, 1, 10)),
      tx(
        '2',
        'expense',
        20000,
        DateTime(2026, 2, 10),
        account: 'card',
      ), // owes 20000
      tx('3', 'transfer', 30000, DateTime(2026, 2, 20), account: 'a', to: 'b'),
    ];
    test('assets, liabilities and FDs at a date', () {
      final p = netWorthAt(
        at: DateTime(2026, 3, 1),
        currencyCode: 'LKR',
        accounts: accounts,
        transactions: txs,
        deposits: [fd(40000, DateTime(2026, 2, 1))],
      );
      // a: 100000+50000-30000 = 120000; b: 30000; FD 40000
      expect(p.assets, 190000);
      expect(p.liabilities, 20000);
      expect(p.net, 170000);
    });
    test(
      'transfers never change the total; closed FDs and other currencies are excluded',
      () {
        final before = netWorthAt(
          at: DateTime(2026, 2, 15),
          currencyCode: 'LKR',
          accounts: accounts,
          transactions: txs,
          deposits: [],
        );
        final after = netWorthAt(
          at: DateTime(2026, 2, 25),
          currencyCode: 'LKR',
          accounts: accounts,
          transactions: txs,
          deposits: [],
        );
        expect(after.net, before.net);
        final closed = netWorthAt(
          at: DateTime(2026, 3, 1),
          currencyCode: 'LKR',
          accounts: [acct('a', 0)],
          transactions: [],
          deposits: [
            fd(1000, DateTime(2026, 1, 1), closed: DateTime(2026, 2, 1)),
          ],
        );
        expect(closed.assets, 0);
        final usd = netWorthAt(
          at: DateTime(2026, 3, 1),
          currencyCode: 'LKR',
          accounts: [acct('u', 5000, code: 'USD')],
          transactions: [],
          deposits: [],
        );
        expect(usd.net, 0);
      },
    );
    test(
      'accounts appear only once they exist; history is one point per month',
      () {
        final late = acct('late', 5000, created: DateTime(2026, 3, 5));
        final h = netWorthHistory(
          from: DateTime(2026, 1, 1),
          to: DateTime(2026, 3, 20),
          currencyCode: 'LKR',
          accounts: [acct('a', 1000), late],
          transactions: [],
          deposits: [],
        );
        expect(h.length, 3);
        expect(h[0].net, 1000);
        expect(h[1].net, 1000);
        expect(h[2].net, 6000);
      },
    );
  });

  group('financial health', () {
    test('perfect habits score 100; weights rescale when data is missing', () {
      final s = computeHealth(
        const HealthInputs(
          savingsRate: 0.25,
          budgetScores: [1, 1],
          liquidAssets: 400000,
          savingsPool: 700000,
          monthlyExpense: 100000,
          assets: 1100000,
          liabilities: 0,
        ),
      );
      expect(s.total, 100);
      expect(s.label, 'Strong');
      final partial = computeHealth(const HealthInputs(savingsRate: 0.10));
      expect(partial.total, 50); // only the savings component is scored
      expect(partial.components.where((c) => c.score == null).length, 4);
      expect(computeHealth(const HealthInputs()).total, isNull);
    });
    test('component maths', () {
      final s = computeHealth(
        const HealthInputs(
          savingsRate: -0.2,
          budgetScores: [0, 0.5],
          liquidAssets: 150000,
          savingsPool: 300000,
          monthlyExpense: 100000,
          assets: 1000000,
          liabilities: 250000,
        ),
      );
      int? sc(String k) => s.components.firstWhere((c) => c.key == k).score;
      expect(sc('savings'), 0);
      expect(sc('budget'), 25);
      expect(sc('liquidity'), 50); // 1.5 of 3 months
      expect(sc('liabilities'), 50); // 25% of 50% cap
      expect(sc('emergency'), 50); // 3 of 6 months
      expect(s.total, 29);
      expect(s.label, 'Needs attention');
      expect(budgetStatusScore('critical'), 0.5);
    });
  });

  group('cash forecast', () {
    final from = DateTime(2026, 3, 1);
    Bill bill(
      String n,
      int amt,
      DateTime due, {
      String rec = 'none',
      bool archived = false,
    }) => Bill(
      id: n,
      name: n,
      amountMinor: amt,
      currencyCode: 'LKR',
      recurrence: rec,
      anchorDay: due.day,
      nextDue: due,
      reminderDays: 3,
      isArchived: archived,
      createdAt: t0,
      updatedAt: t0,
    );
    test('combines income and obligations into a daily balance', () {
      final r = buildForecast(
        opening: 100000,
        from: from,
        days: 30,
        currencyCode: 'LKR',
        bills: [
          bill('Rent', 40000, DateTime(2026, 3, 5), rec: 'monthly'),
          bill('Gone', 1, DateTime(2026, 3, 6), archived: true),
        ],
        subscriptions: [
          Subscription(
            id: 's',
            name: 'TV',
            amountMinor: 1000,
            currencyCode: 'LKR',
            cycle: 'weekly',
            anchorDay: 2,
            nextRenewal: DateTime(2026, 3, 2),
            reminderDays: 3,
            isActive: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        rules: [
          RecurringRule(
            id: 'r',
            name: 'Salary',
            type: 'income',
            amountMinor: 90000,
            currencyCode: 'LKR',
            accountId: 'a',
            categoryId: 'c',
            frequency: 'monthly',
            startDate: DateTime(2026, 2, 25),
            nextDue: DateTime(2026, 3, 25),
            autoPost: true,
            isPaused: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
      );
      expect(r.income, 90000);
      expect(
        r.expenses,
        40000 + 5 * 1000,
      ); // rent + weekly TV on 2, 9, 16, 23, 30
      expect(r.closing, 100000 + 90000 - 45000);
      expect(r.daily.length, 30);
      expect(r.daily.first.balance, 100000); // nothing due on Mar 1
      expect(r.daily[1].balance, 99000); // TV renews on Mar 2
    });
    test('overdue bills hit on day one; other currencies ignored', () {
      final r = buildForecast(
        opening: 5000,
        from: from,
        days: 7,
        currencyCode: 'LKR',
        bills: [
          bill('Late', 2000, DateTime(2026, 2, 20)),
          Bill(
            id: 'u',
            name: 'USD bill',
            amountMinor: 9,
            currencyCode: 'USD',
            recurrence: 'none',
            anchorDay: 3,
            nextDue: DateTime(2026, 3, 3),
            reminderDays: 3,
            isArchived: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        subscriptions: const [],
        rules: const [],
      );
      expect(r.expenses, 2000);
      expect(r.daily.first.balance, 3000);
      expect(r.lowest, 3000);
    });
  });

  group('insights', () {
    String fmt(int m) => 'LKR ${m ~/ 100}';
    test('rules fire with plain-language messages, sorted by severity', () {
      final list = generateInsights(
        InsightInputs(
          fmt: fmt,
          categoryNames: const {'t': 'Transport', 'f': 'Food'},
          thisMonthByCategory: const {'t': 11600, 'f': 5100},
          lastMonthByCategory: const {'t': 10000, 'f': 5000},
          monthIncome: 100000,
          monthExpense: 120000,
          lastMonthExpense: 30000,
          budgets: const [
            BudgetSnapshot(
              id: 'g',
              name: 'Groceries',
              spent: 91000,
              limit: 100000,
            ),
            BudgetSnapshot(id: 'x', name: 'Fun', spent: 120000, limit: 100000),
            BudgetSnapshot(
              id: 'p',
              name: 'Dining',
              spent: 10000,
              limit: 50000,
              projected: 70000,
            ),
            BudgetSnapshot(id: 'ok', name: 'Fine', spent: 1000, limit: 100000),
          ],
          upcoming: const [
            UpcomingItem('Netflix', 150000, 2),
            UpcomingItem('Power', 630000, 5),
          ],
          priceChanges: const [PriceChange('Netflix', 100000, 150000)],
          subscriptionsMonthly: 15000000,
          goals: const [
            GoalSnapshot(id: 'l', name: 'Laptop', saved: 80, target: 100),
            GoalSnapshot(
              id: 'c',
              name: 'Car',
              saved: 10,
              target: 100,
              requiredMonthly: 500,
              monthlyPace: 100,
            ),
          ],
        ),
      );
      String body(String id) => list.firstWhere((i) => i.id == id).body;
      expect(
        body('increase:t'),
        'You spent 16% more on Transport than last month.',
      );
      expect(list.any((i) => i.id == 'increase:f'), isFalse); // only +2%
      expect(
        body('budget-critical:g'),
        'Your Groceries budget has reached 91%.',
      );
      expect(
        list.firstWhere((i) => i.id == 'budget-exceeded:x').severity,
        InsightSeverity.alert,
      );
      expect(list.any((i) => i.id == 'budget-pace:p'), isTrue);
      expect(list.any((i) => i.id.endsWith(':ok')), isFalse);
      expect(
        body('upcoming-7d'),
        contains('LKR 7800 over the next seven days'),
      );
      expect(
        body('price:Netflix'),
        'Netflix now costs LKR 1500, up from LKR 1000.',
      );
      expect(list.any((i) => i.id == 'overspent-income'), isTrue);
      expect(list.any((i) => i.id == 'subs-share'), isTrue);
      expect(list.any((i) => i.id == 'goal-near:l'), isTrue);
      expect(list.any((i) => i.id == 'goal-behind:c'), isTrue);
      final sev = list.map((i) => i.severity.index).toList();
      expect(
        sev,
        [...sev]..sort((a, b) => b.compareTo(a)),
      ); // alerts first, positives last
    });
    test('quiet data yields no insights, and output is deterministic', () {
      final quiet = InsightInputs(fmt: fmt, categoryNames: const {});
      expect(generateInsights(quiet), isEmpty);
      final a = generateInsights(
        InsightInputs(
          fmt: fmt,
          categoryNames: const {},
          upcoming: const [UpcomingItem('x', 100, 1)],
        ),
      );
      final b = generateInsights(
        InsightInputs(
          fmt: fmt,
          categoryNames: const {},
          upcoming: const [UpcomingItem('x', 100, 1)],
        ),
      );
      expect(a.map((i) => i.id), b.map((i) => i.id));
    });
  });

  group('weekly review', () {
    test('week window honours week start; review aggregates the week', () {
      final w = weekWindowFor(DateTime(2026, 3, 18), DateTime.monday);
      expect(w.from, DateTime(2026, 3, 16));
      expect(w.to.day, 22);
      expect(
        weekWindowFor(DateTime(2026, 3, 18), DateTime.sunday).from,
        DateTime(2026, 3, 15),
      );
      final r = buildWeeklyReview(
        window: w,
        weekTransactions: [
          tx('1', 'income', 10000, DateTime(2026, 3, 17)),
          tx('2', 'expense', 3000, DateTime(2026, 3, 18), cat: 'food'),
          tx('3', 'expense', 1000, DateTime(2026, 3, 19), cat: 'fun'),
        ],
        weekSplits: const [],
        savedToGoals: 500,
        budgetsOk: 2,
        budgetsWarn: 1,
        upcoming: const [UpcomingItem('Rent', 4000, 3)],
        insights: const [],
      );
      expect(r.net, 6000);
      expect(r.topCategoryId, 'food');
      expect(r.upcomingTotal, 4000);
      expect(r.insight, isNull);
    });
  });
}
