import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/financial_insights/domain/insights_engine.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/app/app.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/dashboard/application/dashboard_providers.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.now();
  final account = Account(
    id: 'a1',
    name: 'Wallet',
    type: 'cash',
    currencyCode: 'LKR',
    openingBalanceMinor: 0,
    isLiability: false,
    includeInTotals: true,
    isArchived: false,
    sortOrder: 0,
    createdAt: now,
    updatedAt: now,
  );
  final tx = Transaction(
    id: 't1',
    type: 'expense',
    amountMinor: 25000,
    currencyCode: 'LKR',
    accountId: 'a1',
    categoryId: 'c1',
    merchant: 'Keells',
    occurredAt: now,
    createdAt: now,
    updatedAt: now,
  );
  final category = Category(
    id: 'c1',
    name: 'Groceries',
    kind: 'expense',
    colorValue: 0xFF22C55E,
    iconKey: 'groceries',
    isArchived: false,
    createdAt: now,
  );

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object> prefsValues,
  ) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      'profile_done': true,
      'signed_in': true,
      'pin_prompt_done': true,
      ...prefsValues,
    });
    final prefs = await SharedPreferences.getInstance();
    final accounts = [AccountWithBalance(account, 150000 - 25000)];
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsProvider.overrideWith((ref) => Stream.value(accounts)),
          allAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
          allCategoriesProvider.overrideWith((ref) => Stream.value([category])),
          flowProvider.overrideWith((ref, w) => Stream.value([tx])),
          splitsProvider.overrideWith(
            (ref, w) => Stream.value(const <TransactionSplit>[]),
          ),
          recentTransactionsProvider.overrideWith(
            (ref, n) => Stream.value([tx]),
          ),
          budgetProgressProvider.overrideWith(
            (ref) => Stream.value([
              BudgetProgress(
                BudgetPlan(
                  id: 'b1',
                  name: 'Groceries',
                  categoryId: 'c1',
                  period: 'monthly',
                  limitMinor: 100000,
                  currencyCode: 'LKR',
                  alertsEnabled: true,
                  isArchived: false,
                  createdAt: now,
                  updatedAt: now,
                ),
                monthWindow(now),
                92000,
              ),
            ]),
          ),
          goalsProvider.overrideWith(
            (ref) => Stream.value([
              GoalWithSaved(
                SavingsGoal(
                  id: 'g1',
                  name: 'Laptop',
                  targetMinor: 400000,
                  currencyCode: 'LKR',
                  iconKey: 'other',
                  isArchived: false,
                  createdAt: now,
                  updatedAt: now,
                ),
                100000,
              ),
            ]),
          ),
          billsProvider.overrideWith((ref) => Stream.value(const <Bill>[])),
          subscriptionsProvider.overrideWith(
            (ref) => Stream.value(const <Subscription>[]),
          ),
          fixedDepositsProvider.overrideWith(
            (ref) => Stream.value(const <FixedDeposit>[]),
          ),
          priceChangesProvider.overrideWith(
            (ref) => Stream.value(const <PriceChange>[]),
          ),
          allContributionsProvider.overrideWith(
            (ref) => Stream.value(const <GoalContribution>[]),
          ),
          profileProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const ExpensoApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  testWidgets('shows real totals and spending, and privacy mode masks them', (
    tester,
  ) async {
    await pump(tester, {});
    expect(find.text('LKR 1,250.00'), findsWidgets); // balance
    expect(find.text('Spending this month'), findsOneWidget);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Cash flow'), findsOneWidget);
    // Planning sections: a budget at 92% and a goal at 25%.
    expect(find.text('Groceries · Groceries'), findsOneWidget);
    expect(find.text('92% used'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide balances'));
    await tester.pumpAndSettle();
    expect(find.text('LKR 1,250.00'), findsNothing);
    expect(find.byTooltip('Show balances'), findsOneWidget);
  });

  testWidgets('hidden sections and order come from the saved layout', (
    tester,
  ) async {
    await pump(tester, {
      'dashboard_layout':
          '{"compact":false,"sections":[{"id":"recent","visible":true},'
          '{"id":"cash_flow","visible":false}]}',
    });
    expect(find.text('Cash flow'), findsNothing);
    expect(find.text('Recent transactions'), findsOneWidget);
    final recentY = tester.getTopLeft(find.text('Recent transactions')).dy;
    final balanceY = tester.getTopLeft(find.text('Total Balance')).dy;
    expect(recentY, lessThan(balanceY));
  });
}
