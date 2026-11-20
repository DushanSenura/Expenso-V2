import '../../../core/database/app_database.dart';
import '../../recurring_transactions/domain/recurrence.dart';

int subscriptionMonthly(Subscription s) => monthlyEquivalent(
  s.amountMinor,
  Frequency.parse(s.cycle),
  customDays: s.customDays ?? 30,
);

int subscriptionAnnual(Subscription s) => annualEquivalent(
  s.amountMinor,
  Frequency.parse(s.cycle),
  customDays: s.customDays ?? 30,
);

class SubscriptionSummary {
  const SubscriptionSummary({
    required this.activeCount,
    required this.monthlyMinor,
    required this.annualMinor,
    required this.excludedCount,
    required this.topByCost,
    required this.upcoming,
  });

  /// Active subscriptions, regardless of currency.
  final int activeCount;

  /// Totals cover only subscriptions in the primary currency. Others are
  /// never added in, because there is no conversion.
  final int monthlyMinor;
  final int annualMinor;
  final int excludedCount;
  final List<Subscription> topByCost;
  final List<Subscription> upcoming;
}

SubscriptionSummary summarize(
  Iterable<Subscription> all,
  String primaryCurrency,
  DateTime now, {
  int upcomingDays = 30,
}) {
  final active = all.where((s) => s.isActive).toList();
  final primary = active
      .where((s) => s.currencyCode == primaryCurrency)
      .toList();
  final byCost = [...primary]
    ..sort((a, b) => subscriptionMonthly(b).compareTo(subscriptionMonthly(a)));
  final upcoming =
      active
          .where((s) => daysBetween(now, s.nextRenewal) <= upcomingDays)
          .toList()
        ..sort((a, b) => a.nextRenewal.compareTo(b.nextRenewal));
  return SubscriptionSummary(
    activeCount: active.length,
    monthlyMinor: primary.fold(0, (a, s) => a + subscriptionMonthly(s)),
    annualMinor: primary.fold(0, (a, s) => a + subscriptionAnnual(s)),
    excludedCount: active.length - primary.length,
    topByCost: byCost.take(3).toList(),
    upcoming: upcoming,
  );
}
