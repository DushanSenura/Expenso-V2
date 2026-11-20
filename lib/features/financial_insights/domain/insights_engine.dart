/// Deterministic, local insight rules. Nothing here calls a model or a
/// service: the same data always produces the same insights.
enum InsightSeverity { positive, info, warning, alert }

enum InsightKind {
  spending,
  budget,
  obligations,
  recurring,
  savings,
  goals,
  cashFlow,
}

class Insight {
  const Insight({
    required this.id,
    required this.kind,
    required this.severity,
    required this.title,
    required this.body,
    this.route,
  });
  final String id;
  final InsightKind kind;
  final InsightSeverity severity;
  final String title;
  final String body;
  final String? route;
}

class BudgetSnapshot {
  const BudgetSnapshot({
    required this.id,
    required this.name,
    required this.spent,
    required this.limit,
    this.projected,
    this.cautionAt = 0.7,
    this.criticalAt = 0.9,
  });
  final String id;
  final String name;
  final int spent;
  final int limit;

  /// Projected end-of-period spend, if a forecast is available.
  final int? projected;
  final double cautionAt;
  final double criticalAt;
  double get ratio => limit <= 0 ? 0 : spent / limit;
}

class UpcomingItem {
  const UpcomingItem(this.title, this.amountMinor, this.daysAway);
  final String title;
  final int amountMinor;
  final int daysAway;
}

class PriceChange {
  const PriceChange(this.name, this.fromMinor, this.toMinor);
  final String name;
  final int fromMinor;
  final int toMinor;
}

class GoalSnapshot {
  const GoalSnapshot({
    required this.id,
    required this.name,
    required this.saved,
    required this.target,
    this.requiredMonthly,
    this.monthlyPace = 0,
  });
  final String id;
  final String name;
  final int saved;
  final int target;
  final int? requiredMonthly;
  final int monthlyPace;
  double get ratio => target <= 0 ? 0 : saved / target;
}

class InsightInputs {
  const InsightInputs({
    required this.fmt,
    required this.categoryNames,
    this.thisMonthByCategory = const {},
    this.lastMonthByCategory = const {},
    this.monthIncome = 0,
    this.monthExpense = 0,
    this.lastMonthExpense = 0,
    this.budgets = const [],
    this.upcoming = const [],
    this.priceChanges = const [],
    this.goals = const [],
    this.subscriptionsMonthly = 0,
  });

  final String Function(int minor) fmt;
  final Map<String, String> categoryNames;
  final Map<String, int> thisMonthByCategory;
  final Map<String, int> lastMonthByCategory;
  final int monthIncome;
  final int monthExpense;
  final int lastMonthExpense;
  final List<BudgetSnapshot> budgets;

  /// Bills and renewals due within the next 7 days.
  final List<UpcomingItem> upcoming;
  final List<PriceChange> priceChanges;
  final List<GoalSnapshot> goals;
  final int subscriptionsMonthly;
}

String _pct(double v) => '${(v.abs() * 100).round()}%';

List<Insight> generateInsights(InsightInputs i) {
  final out = <Insight>[];

  // Unusual spending increases per category.
  final minDelta = (i.lastMonthExpense * 0.05).round();
  final increases = <(String, int, double)>[];
  for (final e in i.thisMonthByCategory.entries) {
    final last = i.lastMonthByCategory[e.key] ?? 0;
    if (last <= 0) continue;
    final delta = e.value - last;
    final rel = delta / last;
    if (rel >= 0.10 && delta >= (minDelta < 1 ? 1 : minDelta)) {
      increases.add((e.key, delta, rel));
    }
  }
  increases.sort((a, b) => b.$2.compareTo(a.$2));
  for (final (id, _, rel) in increases.take(2)) {
    final name = i.categoryNames[id] ?? 'a category';
    out.add(
      Insight(
        id: 'increase:$id',
        kind: InsightKind.spending,
        severity: InsightSeverity.warning,
        title: 'Higher $name spending',
        body: 'You spent ${_pct(rel)} more on $name than last month.',
      ),
    );
  }

  // Spending more than earned.
  if (i.monthIncome > 0 && i.monthExpense > i.monthIncome) {
    out.add(
      Insight(
        id: 'overspent-income',
        kind: InsightKind.cashFlow,
        severity: InsightSeverity.alert,
        title: 'Spending exceeds income',
        body:
            'This month you have spent ${i.fmt(i.monthExpense - i.monthIncome)} more than you earned.',
      ),
    );
  }

  // Budgets.
  for (final b in i.budgets) {
    if (b.limit <= 0) continue;
    final route = '/budgets/${b.id}';
    if (b.ratio >= 1) {
      out.add(
        Insight(
          id: 'budget-exceeded:${b.id}',
          kind: InsightKind.budget,
          severity: InsightSeverity.alert,
          title: '${b.name} budget exceeded',
          body:
              'You are ${i.fmt(b.spent - b.limit)} over your ${b.name} budget.',
          route: route,
        ),
      );
    } else if (b.ratio >= b.criticalAt) {
      out.add(
        Insight(
          id: 'budget-critical:${b.id}',
          kind: InsightKind.budget,
          severity: InsightSeverity.alert,
          title: '${b.name} budget almost used',
          body: 'Your ${b.name} budget has reached ${_pct(b.ratio)}.',
          route: route,
        ),
      );
    } else if (b.ratio >= b.cautionAt) {
      out.add(
        Insight(
          id: 'budget-caution:${b.id}',
          kind: InsightKind.budget,
          severity: InsightSeverity.warning,
          title: '${b.name} budget at ${_pct(b.ratio)}',
          body: 'Your ${b.name} budget has reached ${_pct(b.ratio)}.',
          route: route,
        ),
      );
    } else if (b.projected != null && b.projected! > b.limit) {
      out.add(
        Insight(
          id: 'budget-pace:${b.id}',
          kind: InsightKind.budget,
          severity: InsightSeverity.warning,
          title: '${b.name} on pace to exceed',
          body:
              'At your current pace, ${b.name} would reach about ${i.fmt(b.projected!)} '
              'against a limit of ${i.fmt(b.limit)} (an estimate).',
          route: route,
        ),
      );
    }
  }

  // Upcoming obligations.
  if (i.upcoming.isNotEmpty) {
    final total = i.upcoming.fold<int>(0, (a, u) => a + u.amountMinor);
    out.add(
      Insight(
        id: 'upcoming-7d',
        kind: InsightKind.obligations,
        severity: InsightSeverity.info,
        title: 'Payments coming up',
        body:
            'Upcoming bills and subscriptions total ${i.fmt(total)} over the next seven days '
            '(${i.upcoming.length} item${i.upcoming.length == 1 ? '' : 's'}).',
        route: '/calendar',
      ),
    );
  }

  // Recurring cost changes.
  for (final p in i.priceChanges) {
    final up = p.toMinor > p.fromMinor;
    out.add(
      Insight(
        id: 'price:${p.name}',
        kind: InsightKind.recurring,
        severity: up ? InsightSeverity.warning : InsightSeverity.positive,
        title: '${p.name} price ${up ? 'increase' : 'drop'}',
        body:
            '${p.name} now costs ${i.fmt(p.toMinor)}, ${up ? 'up' : 'down'} from ${i.fmt(p.fromMinor)}.',
        route: '/subscriptions',
      ),
    );
  }

  // Potential savings: subscription share of income.
  if (i.monthIncome > 0 && i.subscriptionsMonthly > 0) {
    final share = i.subscriptionsMonthly / i.monthIncome;
    if (share >= 0.10) {
      out.add(
        Insight(
          id: 'subs-share',
          kind: InsightKind.savings,
          severity: InsightSeverity.info,
          title: 'Subscriptions are a big slice',
          body:
              'Subscriptions cost about ${i.fmt(i.subscriptionsMonthly)} a month, '
              '${_pct(share)} of this month’s income. Cancelling unused ones is an easy saving.',
          route: '/subscriptions',
        ),
      );
    }
  }

  // Goals.
  for (final g in i.goals) {
    if (g.target <= 0 || g.saved >= g.target) continue;
    if (g.ratio >= 0.75) {
      out.add(
        Insight(
          id: 'goal-near:${g.id}',
          kind: InsightKind.goals,
          severity: InsightSeverity.positive,
          title: '${g.name} is nearly there',
          body:
              'You have saved ${_pct(g.ratio)} of ${g.name}. Only ${i.fmt(g.target - g.saved)} to go.',
          route: '/goals/${g.id}',
        ),
      );
    } else if (g.requiredMonthly != null &&
        g.monthlyPace < g.requiredMonthly!) {
      out.add(
        Insight(
          id: 'goal-behind:${g.id}',
          kind: InsightKind.goals,
          severity: InsightSeverity.warning,
          title: '${g.name} is behind schedule',
          body:
              '${g.name} needs about ${i.fmt(g.requiredMonthly!)} a month to hit its deadline; '
              'you are averaging ${i.fmt(g.monthlyPace)}.',
          route: '/goals/${g.id}',
        ),
      );
    }
  }

  const order = {
    InsightSeverity.alert: 0,
    InsightSeverity.warning: 1,
    InsightSeverity.info: 2,
    InsightSeverity.positive: 3,
  };
  final indexed = out.asMap().entries.toList()
    ..sort((a, b) {
      final c = order[a.value.severity]!.compareTo(order[b.value.severity]!);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [for (final e in indexed) e.value];
}
