import 'dart:math' as math;

import '../../recurring_transactions/domain/recurrence.dart';

enum InterestMethod { simple, compound }

enum Compounding {
  monthly('Monthly', 12),
  quarterly('Quarterly', 4),
  semiannual('Half-yearly', 2),
  annual('Yearly', 1);

  const Compounding(this.label, this.perYear);
  final String label;
  final int perYear;

  static Compounding parse(String s) =>
      values.firstWhere((c) => c.name == s, orElse: () => annual);
}

class FdQuote {
  const FdQuote(this.principal, this.interest, this.days);
  final int principal;
  final int interest;
  final int days;
  int get maturity => principal + interest;
}

/// Estimated interest on [principalMinor] for [days], with a 365-day year.
///
///  * simple:   P x r x t
///  * compound: P x ((1 + r/n)^(n x t) - 1), n = compounding periods per year
///
/// Floating point is used only inside this estimate and the result is rounded
/// to whole minor units. Banks use their own day-count and rounding rules, so
/// the figure is an estimate, not a guaranteed quotation.
int estimateInterest({
  required int principalMinor,
  required int rateBp,
  required int days,
  required InterestMethod method,
  Compounding compounding = Compounding.annual,
}) {
  if (days <= 0 || rateBp <= 0 || principalMinor <= 0) return 0;
  final r = rateBp / 10000;
  final t = days / 365;
  final double interest;
  switch (method) {
    case InterestMethod.simple:
      interest = principalMinor * r * t;
    case InterestMethod.compound:
      final n = compounding.perYear;
      interest = principalMinor * (math.pow(1 + r / n, n * t) - 1);
  }
  return interest.round();
}

FdQuote quoteFor({
  required int principalMinor,
  required int rateBp,
  required DateTime start,
  required DateTime end,
  required InterestMethod method,
  Compounding compounding = Compounding.annual,
}) {
  final days = daysBetween(start, end);
  return FdQuote(
    principalMinor,
    estimateInterest(
      principalMinor: principalMinor,
      rateBp: rateBp,
      days: days,
      method: method,
      compounding: compounding,
    ),
    days < 0 ? 0 : days,
  );
}

/// Interest earned so far (capped at maturity).
int accruedInterest({
  required int principalMinor,
  required int rateBp,
  required DateTime start,
  required DateTime maturity,
  required DateTime now,
  required InterestMethod method,
  Compounding compounding = Compounding.annual,
}) {
  final elapsed = daysBetween(start, now.isAfter(maturity) ? maturity : now);
  return estimateInterest(
    principalMinor: principalMinor,
    rateBp: rateBp,
    days: elapsed,
    method: method,
    compounding: compounding,
  );
}

enum FdPhase { active, matured, closed }

FdPhase phaseOf({
  required String status,
  required DateTime maturity,
  required DateTime now,
}) {
  if (status == 'closed') return FdPhase.closed;
  return daysBetween(now, maturity) <= 0 ? FdPhase.matured : FdPhase.active;
}
