import '../../../core/database/app_database.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import 'insights_engine.dart';

class WeeklyReview {
  const WeeklyReview({
    required this.window,
    required this.income,
    required this.expense,
    required this.topCategoryId,
    required this.topCategoryAmount,
    required this.savedToGoals,
    required this.budgetsOk,
    required this.budgetsWarn,
    required this.upcomingTotal,
    required this.upcomingCount,
    required this.insight,
  });
  final DateWindow window;
  final int income;
  final int expense;
  int get net => income - expense;
  final String? topCategoryId;
  final int topCategoryAmount;

  /// Net allocated to goals during the week (contributions minus withdrawals).
  final int savedToGoals;
  final int budgetsOk;
  final int budgetsWarn;
  final int upcomingTotal;
  final int upcomingCount;
  final Insight? insight;
}

/// The week containing [day], starting on [weekStartDay].
DateWindow weekWindowFor(DateTime day, int weekStartDay) {
  final s = bucketStart(day, Granularity.week, weekStartDay);
  return (from: s, to: endOfDay(DateTime(s.year, s.month, s.day + 6)));
}

WeeklyReview buildWeeklyReview({
  required DateWindow window,
  required Iterable<Transaction> weekTransactions,
  required Iterable<TransactionSplit> weekSplits,
  required int savedToGoals,
  required int budgetsOk,
  required int budgetsWarn,
  required List<UpcomingItem> upcoming,
  required List<Insight> insights,
  Map<String, String> parentOf = const {},
}) {
  final totals = totalsOf(weekTransactions);
  final cats = spendingByCategory(
    weekTransactions,
    weekSplits,
    parentOf: parentOf,
  );
  return WeeklyReview(
    window: window,
    income: totals.income,
    expense: totals.expense,
    topCategoryId: cats.isEmpty ? null : cats.first.categoryId,
    topCategoryAmount: cats.isEmpty ? 0 : cats.first.amountMinor,
    savedToGoals: savedToGoals,
    budgetsOk: budgetsOk,
    budgetsWarn: budgetsWarn,
    upcomingTotal: upcoming.fold(0, (a, u) => a + u.amountMinor),
    upcomingCount: upcoming.length,
    insight: insights.isEmpty ? null : insights.first,
  );
}
