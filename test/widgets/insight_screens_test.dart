import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/features/analytics/application/analytics_providers.dart';
import 'package:expenso_v2/features/financial_insights/domain/financial_health.dart';
import 'package:expenso_v2/features/financial_insights/domain/insights_engine.dart';
import 'package:expenso_v2/features/financial_insights/presentation/insight_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pump(
  WidgetTester tester,
  Widget home,
  List<Override> overrides,
) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ...overrides,
      ],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('health screen explains the score and its components', (
    tester,
  ) async {
    final score = computeHealth(
      const HealthInputs(
        savingsRate: 0.10,
        budgetScores: [1],
        liquidAssets: 150000,
        savingsPool: 300000,
        monthlyExpense: 100000,
        assets: 1000000,
        liabilities: 0,
      ),
    );
    await pump(tester, const FinancialHealthScreen(), [
      healthProvider.overrideWith((ref) => AsyncData(score)),
    ]);
    expect(find.text('What makes up the score'), findsOneWidget);
    expect(find.textContaining('Savings rate'), findsWidgets);
    expect(find.text(score.total.toString()), findsOneWidget);
    expect(find.textContaining('not a credit score'), findsOneWidget);
    await tester.tap(find.text('How it is calculated'));
    await tester.pumpAndSettle();
    expect(find.textContaining('20% or more scores 100'), findsOneWidget);
  });

  testWidgets('health screen handles not-enough-data', (tester) async {
    await pump(tester, const FinancialHealthScreen(), [
      healthProvider.overrideWith(
        (ref) => AsyncData(computeHealth(const HealthInputs())),
      ),
    ]);
    expect(find.text('Not enough data yet'), findsOneWidget);
    expect(find.text('–'), findsOneWidget);
  });

  testWidgets('insights screen lists insights and an empty state', (
    tester,
  ) async {
    await pump(tester, const InsightsScreen(), [
      insightsProvider.overrideWith(
        (ref) => const AsyncData([
          Insight(
            id: 'a',
            kind: InsightKind.budget,
            severity: InsightSeverity.alert,
            title: 'Groceries budget almost used',
            body: 'Your Groceries budget has reached 91%.',
          ),
        ]),
      ),
    ]);
    expect(find.text('Your Groceries budget has reached 91%.'), findsOneWidget);
    expect(find.textContaining('not financial advice'), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // tear the first scope down
    await pump(tester, const InsightsScreen(), [
      insightsProvider.overrideWith((ref) => const AsyncData(<Insight>[])),
    ]);
    expect(find.text('Nothing to flag'), findsOneWidget);
  });
}
