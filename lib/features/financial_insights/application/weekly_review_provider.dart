import '../../categories/data/category_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../analytics/application/analytics_providers.dart';
import '../../analytics/data/analytics_repository.dart';
import '../../bills/data/bill_repository.dart';
import '../../budgets/data/budget_repository.dart';
import '../../budgets/domain/budget_calculations.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../profile/data/primary_currency.dart';
import '../../subscriptions/data/subscription_repository.dart';
import '../domain/insights_engine.dart';
import '../domain/weekly_review.dart';

/// Review of the week containing [day] (any date inside it). Past weeks are
/// rebuilt from stored transactions; budget condition uses each budget's
/// period as of the end of that week.
final weeklyReviewProvider = FutureProvider.autoDispose
    .family<WeeklyReview, DateTime>((ref, day) async {
      final cur = ref.watch(primaryCurrencyProvider);
      final weekStart = ref.watch(weekStartProvider);
      final w = weekWindowFor(day, weekStart);
      final now = DateTime.now();
      final isCurrent = !now.isBefore(w.from) && !now.isAfter(w.to);

      final txs = await ref.watch(flowProvider(w).future);
      final splits = await ref.watch(splitsProvider(w).future);
      final contribs = await ref.watch(allContributionsProvider.future);
      final bills = await ref.watch(billsProvider.future);
      final subs = await ref.watch(subscriptionsProvider.future);
      final th = ref.watch(budgetThresholdsProvider);
      final repo = ref.read(budgetRepositoryProvider);

      var ok = 0, warn = 0;
      final plans = await ref.watch(budgetProgressProvider.future);
      final asOf = w.to.isAfter(now) ? now : w.to;
      for (final p in plans.where((p) => p.plan.currencyCode == cur.code)) {
        final bw = repo.windowOf(p.plan, asOf, weekStart);
        final spent = await repo.spentIn(p.plan, bw);
        final s = statusFor(spent, p.plan.limitMinor, th);
        if (s == BudgetStatus.healthy) {
          ok++;
        } else {
          warn++;
        }
      }

      final saved = contribs
          .where(
            (c) =>
                !c.occurredAt.isBefore(w.from) && !c.occurredAt.isAfter(w.to),
          )
          .fold<int>(0, (a, c) => a + c.amountMinor);
      final List<Insight> insights = isCurrent
          ? (ref.watch(insightsProvider).value ?? const <Insight>[])
          : const <Insight>[];
      return buildWeeklyReview(
        window: w,
        weekTransactions: txs,
        weekSplits: splits,
        savedToGoals: saved,
        budgetsOk: ok,
        budgetsWarn: warn,
        upcoming: isCurrent
            ? upcomingWithin(now, 7, cur.code, bills, subs)
            : const [],
        insights: insights,
        parentOf: ref.watch(categoryTreeProvider).parentOf,
      );
    });
