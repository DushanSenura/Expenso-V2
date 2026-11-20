import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../accounts/data/account_repository.dart';
import '../../bills/data/bill_repository.dart';
import '../../budgets/data/budget_repository.dart';
import '../../budgets/domain/budget_calculations.dart';
import '../../categories/data/category_repository.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../financial_insights/domain/cash_forecast.dart';
import '../../financial_insights/domain/financial_health.dart';
import '../../financial_insights/domain/insights_engine.dart';
import '../../fixed_deposits/data/fd_repository.dart';
import '../../fixed_deposits/domain/fd_calculator.dart';
import '../../profile/data/primary_currency.dart';
import '../../recurring_transactions/data/recurring_service.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../savings_goals/data/goal_repository.dart';
import '../../savings_goals/domain/goal_calculations.dart';
import '../../subscriptions/data/subscription_repository.dart';
import '../../subscriptions/domain/subscription_analytics.dart';
import '../data/analytics_repository.dart';
import '../domain/analytics_calculations.dart';
import '../domain/net_worth.dart';

/// Account types counted as everyday cash, and as savings, for health/forecast.
const cashTypes = {'cash', 'bank', 'current', 'digitalWallet'};
const savingsTypes = {'savings', 'investment'};

/// First error among [values], or "still loading" when any lacks data.
AsyncValue<R>? _gate<R>(List<AsyncValue<Object?>> values) {
  for (final v in values) {
    if (v.hasError) {
      return AsyncError<R>(v.error!, v.stackTrace ?? StackTrace.current);
    }
  }
  if (values.any((v) => !v.hasValue)) return AsyncLoading<R>();
  return null;
}

// ---------------------------------------------------------------- reports

enum ReportRange {
  week('Week'),
  month('Month'),
  quarter('Quarter'),
  year('Year'),
  custom('Custom');

  const ReportRange(this.label);
  final String label;
}

class ReportSelection {
  const ReportSelection(this.range, [this.custom]);
  final ReportRange range;
  final DateTimeRange? custom;
}

class ReportSelectionController extends Notifier<ReportSelection> {
  @override
  ReportSelection build() => const ReportSelection(ReportRange.month);
  void preset(ReportRange r) => state = ReportSelection(r, state.custom);
  void custom(DateTimeRange r) =>
      state = ReportSelection(ReportRange.custom, r);
}

final reportSelectionProvider =
    NotifierProvider<ReportSelectionController, ReportSelection>(
      ReportSelectionController.new,
    );

/// The selected window and the equally long window right before it.
({DateWindow window, DateWindow previous}) reportWindows(
  ReportSelection s,
  DateTime now,
  int weekStartDay,
) {
  final today = startOfDay(now);
  DateWindow w;
  switch (s.range) {
    case ReportRange.week:
      final from = bucketStart(today, Granularity.week, weekStartDay);
      w = (
        from: from,
        to: endOfDay(DateTime(from.year, from.month, from.day + 6)),
      );
    case ReportRange.month:
      w = monthWindow(today);
    case ReportRange.quarter:
      final qStart = DateTime(today.year, ((today.month - 1) ~/ 3) * 3 + 1, 1);
      w = (
        from: qStart,
        to: DateTime(
          qStart.year,
          qStart.month + 3,
          1,
        ).subtract(const Duration(milliseconds: 1)),
      );
    case ReportRange.year:
      w = (
        from: DateTime(today.year, 1, 1),
        to: DateTime(today.year, 12, 31, 23, 59, 59, 999),
      );
    case ReportRange.custom:
      final c = s.custom;
      w = c == null
          ? monthWindow(today)
          : (from: startOfDay(c.start), to: endOfDay(c.end));
  }
  // Previous period: same calendar unit for month/quarter/year, otherwise
  // the same number of days immediately before.
  DateWindow p;
  switch (s.range) {
    case ReportRange.month:
      p = monthWindow(DateTime(w.from.year, w.from.month - 1, 1));
    case ReportRange.quarter:
      final ps = DateTime(w.from.year, w.from.month - 3, 1);
      p = (
        from: ps,
        to: DateTime(
          ps.year,
          ps.month + 3,
          1,
        ).subtract(const Duration(milliseconds: 1)),
      );
    case ReportRange.year:
      p = (
        from: DateTime(w.from.year - 1, 1, 1),
        to: DateTime(w.from.year - 1, 12, 31, 23, 59, 59, 999),
      );
    default:
      final days = daysInclusive(w.from, w.to);
      final from = DateTime(w.from.year, w.from.month, w.from.day - days);
      p = (
        from: from,
        to: endOfDay(DateTime(w.from.year, w.from.month, w.from.day - 1)),
      );
  }
  return (window: w, previous: p);
}

final reportWindowsProvider = Provider(
  (ref) => reportWindows(
    ref.watch(reportSelectionProvider),
    DateTime.now(),
    ref.watch(weekStartProvider),
  ),
);

class ReportData {
  const ReportData({
    required this.window,
    required this.previous,
    required this.summary,
    required this.previousSummary,
    required this.spending,
    required this.spendingChanges,
    required this.merchants,
    required this.weekday,
    required this.spikes,
    required this.trend,
    required this.netWorthNow,
    required this.netWorthHistory,
    required this.accounts,
    required this.budgets,
    required this.subscriptionsMonthly,
    required this.subscriptionsAnnual,
    required this.recurringExpenseMonthly,
    required this.goals,
    required this.fdPrincipal,
    required this.fdEstimatedMaturity,
    required this.currency,
  });
  final DateWindow window;
  final DateWindow previous;
  final PeriodSummary summary;
  final PeriodSummary previousSummary;
  final List<CategorySlice> spending;
  final List<CategoryChange> spendingChanges;
  final List<MerchantStat> merchants;
  final WeekdaySplit weekday;
  final List<Spike> spikes;
  final List<MonthPoint> trend;
  final NetWorthPoint netWorthNow;
  final List<NetWorthPoint> netWorthHistory;
  final List<AccountWithBalance> accounts;
  final List<BudgetProgress> budgets;
  final int subscriptionsMonthly;
  final int subscriptionsAnnual;
  final int recurringExpenseMonthly;
  final List<GoalWithSaved> goals;
  final int fdPrincipal;
  final int fdEstimatedMaturity;
  final Currency currency;
}

final reportDataProvider = Provider<AsyncValue<ReportData>>((ref) {
  final cur = ref.watch(primaryCurrencyProvider);
  final w = ref.watch(reportWindowsProvider);
  final now = DateTime.now();
  final flow = ref.watch(flowProvider(w.window));
  final prevFlow = ref.watch(flowProvider(w.previous));
  final splits = ref.watch(splitsProvider(w.window));
  final prevSplits = ref.watch(splitsProvider(w.previous));
  final all = ref.watch(allTransactionsProvider);
  final accounts = ref.watch(allAccountsProvider);
  final fds = ref.watch(fixedDepositsProvider);
  final goals = ref.watch(goalsProvider);
  final budgets = ref.watch(budgetProgressProvider);
  final subs = ref.watch(subscriptionsProvider);
  final rules = ref.watch(recurringRulesProvider);

  final gate = _gate<ReportData>([
    flow,
    prevFlow,
    splits,
    prevSplits,
    all,
    accounts,
    fds,
    goals,
    budgets,
    subs,
    rules,
  ]);
  if (gate != null) return gate;

  final txs = flow.value!;
  final acctRows = accounts.value!;
  final deposits = fds.value!;
  final summary = summarizePeriod(txs, w.window.from, w.window.to, now: now);
  final prevSummary = summarizePeriod(
    prevFlow.value!,
    w.previous.from,
    w.previous.to,
    now: now,
  );
  final spending = spendingByCategory(txs, splits.value!);
  final prevSpending = spendingByCategory(prevFlow.value!, prevSplits.value!);

  final earliest = all.value!.isEmpty
      ? now
      : all.value!.first.occurredAt.isBefore(now)
      ? all.value!.first.occurredAt
      : now;
  final histFrom = DateTime(earliest.year, earliest.month, 1);
  final minFrom = DateTime(now.year, now.month - 11, 1);
  final rows = acctRows.map((a) => a.account).toList();
  final history = netWorthHistory(
    from: histFrom.isBefore(minFrom) ? minFrom : histFrom,
    to: now,
    currencyCode: cur.code,
    accounts: rows,
    transactions: all.value!,
    deposits: deposits,
  );

  final summ = summarize(subs.value!, cur.code, now);
  final recurringMonthly = rules.value!
      .where(
        (r) => !r.isPaused && r.type == 'expense' && r.currencyCode == cur.code,
      )
      .fold<int>(
        0,
        (a, r) =>
            a +
            monthlyEquivalent(
              r.amountMinor,
              Frequency.parse(r.frequency),
              customDays: r.customDays ?? 30,
            ),
      );
  final active = deposits.where(
    (f) => f.status == 'active' && f.currencyCode == cur.code,
  );

  return AsyncData(
    ReportData(
      window: w.window,
      previous: w.previous,
      summary: summary,
      previousSummary: prevSummary,
      spending: spending,
      spendingChanges: compareCategories(spending, prevSpending),
      merchants: merchantTotals(txs),
      weekday: weekdayWeekend(txs, w.window.from, w.window.to, now: now),
      spikes: spendingSpikes(txs, w.window.from, w.window.to, now: now),
      trend: monthlyTrend(
        all.value!.where((t) => t.currencyCode == cur.code),
        DateTime(now.year, now.month - 5, 1),
        now,
      ),
      netWorthNow: history.isEmpty
          ? netWorthAt(
              at: now,
              currencyCode: cur.code,
              accounts: rows,
              transactions: all.value!,
              deposits: deposits,
            )
          : history.last,
      netWorthHistory: history,
      accounts: acctRows.where((a) => !a.account.isArchived).toList(),
      budgets: budgets.value!,
      subscriptionsMonthly: summ.monthlyMinor,
      subscriptionsAnnual: summ.annualMinor,
      recurringExpenseMonthly: recurringMonthly,
      goals: goals.value!,
      fdPrincipal: active.fold(0, (a, f) => a + f.principalMinor),
      fdEstimatedMaturity: active.fold(
        0,
        (a, f) =>
            a +
            quoteFor(
              principalMinor: f.principalMinor,
              rateBp: f.rateBp,
              start: f.startDate,
              end: f.maturityDate,
              method: f.method == 'compound'
                  ? InterestMethod.compound
                  : InterestMethod.simple,
              compounding: Compounding.parse(f.compounding),
            ).maturity,
      ),
      currency: cur,
    ),
  );
});

// ----------------------------------------------------------------- health

final healthProvider = Provider<AsyncValue<HealthScore>>((ref) {
  final cur = ref.watch(primaryCurrencyProvider);
  final now = DateTime.now();
  final win90 = (
    from: startOfDay(DateTime(now.year, now.month, now.day - 89)),
    to: endOfDay(now),
  );
  final flow = ref.watch(flowProvider(win90));
  final accounts = ref.watch(allAccountsProvider);
  final fds = ref.watch(fixedDepositsProvider);
  final budgets = ref.watch(budgetProgressProvider);
  final all = ref.watch(allTransactionsProvider);
  final th = ref.watch(budgetThresholdsProvider);
  final gate = _gate<HealthScore>([flow, accounts, fds, budgets, all]);
  if (gate != null) return gate;

  final t = totalsOf(flow.value!);
  final rows = accounts.value!.where(
    (a) =>
        !a.account.isArchived &&
        a.account.includeInTotals &&
        a.account.currencyCode == cur.code,
  );
  final liquid = rows
      .where(
        (a) => !a.account.isLiability && cashTypes.contains(a.account.type),
      )
      .fold<int>(0, (s, a) => s + a.balanceMinor);
  final activeFds = fds.value!
      .where((f) => f.status == 'active' && f.currencyCode == cur.code)
      .fold<int>(0, (s, f) => s + f.principalMinor);
  final savings = rows
      .where(
        (a) => !a.account.isLiability && savingsTypes.contains(a.account.type),
      )
      .fold<int>(0, (s, a) => s + a.balanceMinor);
  final nw = netWorthAt(
    at: now,
    currencyCode: cur.code,
    accounts: accounts.value!.map((a) => a.account),
    transactions: all.value!,
    deposits: fds.value!,
  );
  return AsyncData(
    computeHealth(
      HealthInputs(
        savingsRate: t.income > 0 ? (t.income - t.expense) / t.income : null,
        budgetScores: [
          for (final b in budgets.value!.where(
            (b) => b.plan.currencyCode == cur.code,
          ))
            budgetStatusScore(statusFor(b.spent, b.plan.limitMinor, th).name),
        ],
        liquidAssets: liquid,
        savingsPool: savings + activeFds,
        monthlyExpense: (t.expense / 3).round(),
        assets: nw.assets,
        liabilities: nw.liabilities,
      ),
    ),
  );
});

// --------------------------------------------------------------- insights

List<UpcomingItem> upcomingWithin(
  DateTime now,
  int days,
  String currencyCode,
  Iterable<Bill> bills,
  Iterable<Subscription> subs,
) {
  final out = <UpcomingItem>[];
  for (final b in bills.where(
    (b) => !b.isArchived && b.nextDue != null && b.currencyCode == currencyCode,
  )) {
    final d = daysBetween(now, b.nextDue!);
    if (d <= days) out.add(UpcomingItem(b.name, b.amountMinor, d));
  }
  for (final s in subs.where(
    (s) => s.isActive && s.currencyCode == currencyCode,
  )) {
    final d = daysBetween(now, s.nextRenewal);
    if (d >= 0 && d <= days) out.add(UpcomingItem(s.name, s.amountMinor, d));
  }
  out.sort((a, b) => a.daysAway.compareTo(b.daysAway));
  return out;
}

final insightsProvider = Provider<AsyncValue<List<Insight>>>((ref) {
  final cur = ref.watch(primaryCurrencyProvider);
  final now = DateTime.now();
  final thisW = monthWindow(now);
  final lastW = monthWindow(DateTime(now.year, now.month - 1, 1));
  final cats = ref.watch(allCategoriesProvider);
  final thisFlow = ref.watch(flowProvider(thisW));
  final lastFlow = ref.watch(flowProvider(lastW));
  final thisSplits = ref.watch(splitsProvider(thisW));
  final lastSplits = ref.watch(splitsProvider(lastW));
  final budgets = ref.watch(budgetProgressProvider);
  final bills = ref.watch(billsProvider);
  final subs = ref.watch(subscriptionsProvider);
  final changes = ref.watch(priceChangesProvider);
  final goals = ref.watch(goalsProvider);
  final contribs = ref.watch(allContributionsProvider);
  final th = ref.watch(budgetThresholdsProvider);
  final gate = _gate<List<Insight>>([
    cats,
    thisFlow,
    lastFlow,
    thisSplits,
    lastSplits,
    budgets,
    bills,
    subs,
    changes,
    goals,
    contribs,
  ]);
  if (gate != null) return gate;

  final nowTotals = totalsOf(thisFlow.value!);
  final lastTotals = totalsOf(lastFlow.value!);
  Map<String, int> byCat(List<Transaction> t, List<TransactionSplit> s) => {
    for (final c in spendingByCategory(t, s)) c.categoryId: c.amountMinor,
  };

  final byGoal = <String, List<GoalEntry>>{};
  for (final c in contribs.value!) {
    (byGoal[c.goalId] ??= []).add(GoalEntry(c.amountMinor, c.occurredAt));
  }

  return AsyncData(
    generateInsights(
      InsightInputs(
        fmt: (m) => Money(m, cur).format(),
        categoryNames: {for (final c in cats.value!) c.id: c.name},
        thisMonthByCategory: byCat(thisFlow.value!, thisSplits.value!),
        lastMonthByCategory: byCat(lastFlow.value!, lastSplits.value!),
        monthIncome: nowTotals.income,
        monthExpense: nowTotals.expense,
        lastMonthExpense: lastTotals.expense,
        budgets: [
          for (final b in budgets.value!.where(
            (b) => b.plan.alertsEnabled && b.plan.currencyCode == cur.code,
          ))
            BudgetSnapshot(
              id: b.plan.id,
              name: b.plan.name,
              spent: b.spent,
              limit: b.plan.limitMinor,
              projected: forecastFor(
                period: b.period,
                spent: b.spent,
                limit: b.plan.limitMinor,
                window: b.window,
                now: now,
              )?.projectedMinor,
              cautionAt: th.caution,
              criticalAt: th.critical,
            ),
        ],
        upcoming: upcomingWithin(now, 7, cur.code, bills.value!, subs.value!),
        priceChanges: changes.value!,
        subscriptionsMonthly: summarize(
          subs.value!,
          cur.code,
          now,
        ).monthlyMinor,
        goals: [
          for (final g in goals.value!.where(
            (g) => !g.goal.isArchived && g.goal.currencyCode == cur.code,
          ))
            GoalSnapshot(
              id: g.goal.id,
              name: g.goal.name,
              saved: g.savedMinor,
              target: g.goal.targetMinor,
              requiredMonthly: requiredMonthly(
                target: g.goal.targetMinor,
                saved: g.savedMinor,
                deadline: g.goal.deadline,
                now: now,
              ),
              monthlyPace: averageMonthly(byGoal[g.goal.id] ?? const [], now),
            ),
        ],
      ),
    ),
  );
});

// --------------------------------------------------------------- forecast

final forecastProvider = Provider.family<AsyncValue<ForecastResult>, int>((
  ref,
  days,
) {
  final cur = ref.watch(primaryCurrencyProvider);
  final accounts = ref.watch(allAccountsProvider);
  final bills = ref.watch(billsProvider);
  final subs = ref.watch(subscriptionsProvider);
  final rules = ref.watch(recurringRulesProvider);
  final gate = _gate<ForecastResult>([accounts, bills, subs, rules]);
  if (gate != null) return gate;
  final opening = accounts.value!
      .where(
        (a) =>
            !a.account.isArchived &&
            a.account.includeInTotals &&
            !a.account.isLiability &&
            a.account.currencyCode == cur.code &&
            (cashTypes.contains(a.account.type) || a.account.type == 'savings'),
      )
      .fold<int>(0, (s, a) => s + a.balanceMinor);
  return AsyncData(
    buildForecast(
      opening: opening,
      from: DateTime.now(),
      days: days,
      currencyCode: cur.code,
      bills: bills.value!,
      subscriptions: subs.value!,
      rules: rules.value!,
    ),
  );
});
