import 'package:flutter/material.dart';
import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/financial_insights/domain/insights_engine.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/app/app.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/dashboard/application/dashboard_providers.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('navigates between tabs', (tester) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      'profile_done': true,
      'signed_in': true,
      'pin_prompt_done': true,
    });
    final prefs = await SharedPreferences.getInstance();

    // Native SQLite cannot run under the widget tester's fake clock, so the
    // account stream is stubbed here; the database itself is covered by
    // test/unit/database_test.dart.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountsProvider.overrideWith(
            (ref) => Stream.value(const <AccountWithBalance>[]),
          ),
          allAccountsProvider.overrideWith(
            (ref) => Stream.value(const <AccountWithBalance>[]),
          ),
          allCategoriesProvider.overrideWith(
            (ref) => Stream.value(const <Category>[]),
          ),
          flowProvider.overrideWith(
            (ref, w) => Stream.value(const <Transaction>[]),
          ),
          splitsProvider.overrideWith(
            (ref, w) => Stream.value(const <TransactionSplit>[]),
          ),
          recentTransactionsProvider.overrideWith(
            (ref, n) => Stream.value(const <Transaction>[]),
          ),
          budgetProgressProvider.overrideWith(
            (ref) => Stream.value(const <BudgetProgress>[]),
          ),
          goalsProvider.overrideWith(
            (ref) => Stream.value(const <GoalWithSaved>[]),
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
    await tester.pump(const Duration(seconds: 2)); // splash delay timer
    await tester.pumpAndSettle();
    expect(find.text('Total Balance'), findsOneWidget);

    // Tab labels also appear as dashboard section titles, so target the bar.
    Finder navLabel(String s) => find.descendant(
      of: find.byType(
        NavigationRail,
      ), // the default 800px test window is a tablet
      matching: find.text(s),
    );
    await tester.tap(navLabel('Budgets'));
    await tester.pumpAndSettle();
    expect(find.text('No budgets yet'), findsOneWidget);

    await tester.tap(navLabel('More'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  });
}
