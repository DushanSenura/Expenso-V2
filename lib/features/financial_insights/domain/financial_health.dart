/// Transparent 0-100 financial health indicator.
///
/// It is an educational summary of a few habits, not a credit score and not
/// professional financial advice. Each component is scored 0-100 on its own
/// and the total is the weighted average of the components that have enough
/// data (missing ones are left out and the remaining weights are rescaled).
class HealthInputs {
  const HealthInputs({
    this.savingsRate,
    this.budgetScores = const [],
    this.liquidAssets = 0,
    this.savingsPool = 0,
    this.monthlyExpense = 0,
    this.assets = 0,
    this.liabilities = 0,
  });

  /// Net / income over the recent period, or null when there is no income.
  final double? savingsRate;

  /// One 0-1 score per active budget (1 = healthy ... 0 = exceeded).
  final List<double> budgetScores;

  /// Cash in everyday accounts.
  final int liquidAssets;

  /// Savings accounts + goal allocations + fixed deposits.
  final int savingsPool;

  /// Average monthly spending.
  final int monthlyExpense;
  final int assets;
  final int liabilities;
}

class HealthComponent {
  const HealthComponent({
    required this.key,
    required this.name,
    required this.weight,
    required this.score,
    required this.explanation,
  });
  final String key;
  final String name;
  final double weight;

  /// null = not enough data to score.
  final int? score;
  final String explanation;
}

class HealthScore {
  const HealthScore(this.total, this.components);
  final int? total;
  final List<HealthComponent> components;

  String get label {
    final t = total;
    if (t == null) return 'Not enough data yet';
    if (t >= 80) return 'Strong';
    if (t >= 60) return 'Good';
    if (t >= 40) return 'Fair';
    return 'Needs attention';
  }
}

int _clamp100(double v) => v.clamp(0, 100).round();

const healthMethodology = <String, String>{
  'savings':
      'Savings rate (30%): the share of income you keep. 20% or more scores 100; 0% or less scores 0.',
  'budget':
      'Budget adherence (25%): average of your budgets, where healthy = 100, caution = 75, critical = 50 and exceeded = 0.',
  'liquidity':
      'Liquidity (20%): months of average spending covered by cash in everyday accounts. 3 months or more scores 100.',
  'liabilities':
      'Liability burden (15%): debts compared with assets. No debt scores 100; debts at 50% of assets or more score 0.',
  'emergency':
      'Emergency savings (10%): months of spending covered by savings accounts, goals and deposits. 6 months or more scores 100.',
};

HealthScore computeHealth(HealthInputs i) {
  final comps = <HealthComponent>[];

  // Savings rate
  if (i.savingsRate == null) {
    comps.add(
      const HealthComponent(
        key: 'savings',
        name: 'Savings rate',
        weight: 0.30,
        score: null,
        explanation: 'No income recorded in the period yet.',
      ),
    );
  } else {
    final r = i.savingsRate!;
    comps.add(
      HealthComponent(
        key: 'savings',
        name: 'Savings rate',
        weight: 0.30,
        score: _clamp100(r / 0.20 * 100),
        explanation: 'You kept ${(r * 100).round()}% of your income.',
      ),
    );
  }

  // Budget adherence
  if (i.budgetScores.isEmpty) {
    comps.add(
      const HealthComponent(
        key: 'budget',
        name: 'Budget adherence',
        weight: 0.25,
        score: null,
        explanation: 'Create a budget to include this.',
      ),
    );
  } else {
    final avg = i.budgetScores.reduce((a, b) => a + b) / i.budgetScores.length;
    comps.add(
      HealthComponent(
        key: 'budget',
        name: 'Budget adherence',
        weight: 0.25,
        score: _clamp100(avg * 100),
        explanation: 'Across ${i.budgetScores.length} budget(s).',
      ),
    );
  }

  // Liquidity and emergency savings need a spending baseline.
  if (i.monthlyExpense <= 0) {
    comps.add(
      const HealthComponent(
        key: 'liquidity',
        name: 'Liquidity',
        weight: 0.20,
        score: null,
        explanation: 'Needs some recorded spending to compare against.',
      ),
    );
  } else {
    final months = i.liquidAssets / i.monthlyExpense;
    comps.add(
      HealthComponent(
        key: 'liquidity',
        name: 'Liquidity',
        weight: 0.20,
        score: _clamp100(months / 3 * 100),
        explanation:
            'Cash covers about ${months < 0 ? 0 : months.toStringAsFixed(1)} month(s) of spending.',
      ),
    );
  }

  // Liability burden
  if (i.assets <= 0 && i.liabilities <= 0) {
    comps.add(
      const HealthComponent(
        key: 'liabilities',
        name: 'Liability burden',
        weight: 0.15,
        score: null,
        explanation: 'No balances recorded yet.',
      ),
    );
  } else if (i.liabilities <= 0) {
    comps.add(
      const HealthComponent(
        key: 'liabilities',
        name: 'Liability burden',
        weight: 0.15,
        score: 100,
        explanation: 'No debts recorded.',
      ),
    );
  } else {
    final ratio = i.assets <= 0 ? 1.0 : i.liabilities / i.assets;
    comps.add(
      HealthComponent(
        key: 'liabilities',
        name: 'Liability burden',
        weight: 0.15,
        score: _clamp100((1 - ratio / 0.5) * 100),
        explanation: 'Debts are ${(ratio * 100).round()}% of assets.',
      ),
    );
  }

  if (i.monthlyExpense <= 0) {
    comps.add(
      const HealthComponent(
        key: 'emergency',
        name: 'Emergency savings',
        weight: 0.10,
        score: null,
        explanation: 'Needs some recorded spending to compare against.',
      ),
    );
  } else {
    final months = i.savingsPool / i.monthlyExpense;
    comps.add(
      HealthComponent(
        key: 'emergency',
        name: 'Emergency savings',
        weight: 0.10,
        score: _clamp100(months / 6 * 100),
        explanation:
            'Savings cover about ${months < 0 ? 0 : months.toStringAsFixed(1)} month(s) of spending.',
      ),
    );
  }

  final scored = comps.where((c) => c.score != null).toList();
  if (scored.isEmpty) return HealthScore(null, comps);
  final w = scored.fold<double>(0, (a, c) => a + c.weight);
  final total = scored.fold<double>(0, (a, c) => a + c.score! * c.weight) / w;
  return HealthScore(total.round(), comps);
}

/// 1.0 healthy ... 0.0 exceeded, from a budget's status name.
double budgetStatusScore(String statusName) => switch (statusName) {
  'healthy' => 1.0,
  'caution' => 0.75,
  'critical' => 0.5,
  _ => 0.0,
};
