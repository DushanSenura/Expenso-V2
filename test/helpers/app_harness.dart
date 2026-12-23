import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/app/app.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/dashboard/application/dashboard_providers.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/financial_insights/domain/insights_engine.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/notifications/data/notification_service.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pumps the whole app past onboarding with stubbed data streams (native
/// SQLite cannot run under the widget tester's fake clock).
Future<void> pumpExpenso(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  Map<String, Object> prefs = const {},
  double textScale = 1,
  bool systemReduceMotion = false,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    'onboarding_done': true,
    'profile_done': true,
    if (brightness == Brightness.dark)
      'theme_mode': 'dark'
    else
      'theme_mode': 'light',
    ...prefs,
  });
  final sp = await SharedPreferences.getInstance();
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
  final accounts = [AccountWithBalance(account, 125000)];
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

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  if (systemReduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  }
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        pinHasherProvider.overrideWithValue(const PinHasher(iterations: 10)),
        accountsProvider.overrideWith((ref) => Stream.value(accounts)),
        allAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
        allCategoriesProvider.overrideWith((ref) => Stream.value([category])),
        flowProvider.overrideWith((ref, w) => Stream.value([tx])),
        splitsProvider.overrideWith(
          (ref, w) => Stream.value(const <TransactionSplit>[]),
        ),
        recentTransactionsProvider.overrideWith((ref, n) => Stream.value([tx])),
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
        unreadNotificationsProvider.overrideWith((ref) => Stream.value(2)),
        profileProvider.overrideWith((ref) => Stream.value(null)),
        // No real database under the widget tester's fake clock.
        notificationAutoSyncProvider.overrideWith((ref) {}),
        ...overrides,
      ],
      child: const ExpensoApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 2)); // splash delay timer
  await tester.pumpAndSettle();
}
