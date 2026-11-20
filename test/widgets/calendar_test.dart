import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/dashboard/application/dashboard_providers.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/money_calendar/presentation/money_calendar_screen.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:expenso_v2/features/recurring_transactions/data/recurring_service.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('calendar shows a scheduled bill on its day and lists it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 15);
    final bill = Bill(
      id: 'b1',
      name: 'Electricity',
      amountMinor: 350000,
      currencyCode: 'LKR',
      recurrence: 'monthly',
      anchorDay: 15,
      nextDue: due,
      reminderDays: 3,
      isArchived: false,
      createdAt: now,
      updatedAt: now,
    );
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          flowProvider.overrideWith(
            (ref, w) => Stream.value(const <Transaction>[]),
          ),
          billsProvider.overrideWith((ref) => Stream.value([bill])),
          subscriptionsProvider.overrideWith(
            (ref) => Stream.value(const <Subscription>[]),
          ),
          recurringRulesProvider.overrideWith(
            (ref) => Stream.value(const <RecurringRule>[]),
          ),
          fixedDepositsProvider.overrideWith(
            (ref) => Stream.value(const <FixedDeposit>[]),
          ),
          goalsProvider.overrideWith(
            (ref) => Stream.value(const <GoalWithSaved>[]),
          ),
          profileProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const MoneyCalendarScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Month view: tap the 15th and see the bill in the day sheet.
    await tester.tap(find.text('15').first);
    await tester.pumpAndSettle();
    expect(find.text('Electricity'), findsOneWidget);
    expect(find.textContaining('scheduled'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10)); // dismiss sheet
    await tester.pumpAndSettle();

    // Agenda lists the same item.
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.text('Electricity'), findsOneWidget);
  });
}
