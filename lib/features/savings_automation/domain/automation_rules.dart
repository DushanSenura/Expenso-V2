class RuleType {
  const RuleType._();
  static const percentIncome = 'percent_income';
  static const fixedOnIncome = 'fixed_on_income';
  static const roundUp = 'round_up';
  static const monthlySurplus = 'monthly_surplus';

  static const labels = {
    percentIncome: 'Percentage of income',
    fixedOnIncome: 'Fixed amount per income',
    roundUp: 'Round up purchases',
    monthlySurplus: 'Share of monthly surplus',
  };
}

/// Minimal view of a rule/transaction so the maths stays testable.
class RuleSpec {
  const RuleSpec({
    required this.type,
    this.valueMinor = 0,
    this.percentBp = 0,
    this.incomeCategoryId,
  });
  final String type;
  final int valueMinor;
  final int percentBp;
  final String? incomeCategoryId;
}

class TxFacts {
  const TxFacts({
    required this.type,
    required this.amountMinor,
    this.categoryId,
  });
  final String type;
  final int amountMinor;
  final String? categoryId;
}

/// Allocation produced by [rule] for [tx], or null when it does not apply.
int? allocationFor(RuleSpec rule, TxFacts tx) {
  switch (rule.type) {
    case RuleType.percentIncome:
      if (tx.type != 'income' || !_categoryOk(rule, tx)) return null;
      final v = _roundDiv(tx.amountMinor * rule.percentBp, 10000);
      return v > 0 ? v : null;
    case RuleType.fixedOnIncome:
      if (tx.type != 'income' || !_categoryOk(rule, tx)) return null;
      return rule.valueMinor > 0 ? rule.valueMinor : null;
    case RuleType.roundUp:
      if (tx.type != 'expense' || rule.valueMinor <= 0) return null;
      final rem = tx.amountMinor % rule.valueMinor;
      return rem == 0 ? null : rule.valueMinor - rem;
  }
  return null;
}

/// Share of a month's surplus (income - expenses); null when none.
int? surplusAllocation(RuleSpec rule, int incomeMinor, int expenseMinor) {
  if (rule.type != RuleType.monthlySurplus) return null;
  final surplus = incomeMinor - expenseMinor;
  if (surplus <= 0) return null;
  final v = _roundDiv(surplus * rule.percentBp, 10000);
  return v > 0 ? v : null;
}

bool _categoryOk(RuleSpec r, TxFacts t) =>
    r.incomeCategoryId == null || r.incomeCategoryId == t.categoryId;

int _roundDiv(int n, int d) => (n + d ~/ 2) ~/ d;

String surplusKey(int year, int month) =>
    'surplus:$year-${month.toString().padLeft(2, '0')}';
