import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/audit/presentation/audit_history_screen.dart';
import 'package:expenso_v2/features/authentication/presentation/pin_setup_screen.dart';
import 'package:expenso_v2/features/backup/presentation/backup_screen.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/bills/presentation/bills_screen.dart';
import 'package:expenso_v2/features/categories/presentation/categories_screen.dart';
import 'package:expenso_v2/features/export/presentation/export_screen.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/fixed_deposits/presentation/fd_screens.dart';
import 'package:expenso_v2/features/merchants/presentation/merchants_screen.dart';
import 'package:expenso_v2/features/more/presentation/more_screen.dart';
import 'package:expenso_v2/features/notifications/presentation/notification_screens.dart';
import 'package:expenso_v2/features/onboarding/presentation/onboarding_screen.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/recurring_transactions/presentation/recurring_screen.dart';
import 'package:expenso_v2/features/reports/presentation/reports_screen.dart';
import 'package:expenso_v2/features/settings/presentation/about_screen.dart';
import 'package:expenso_v2/features/settings/presentation/finance_settings_screen.dart';
import 'package:expenso_v2/features/settings/presentation/security_settings_screen.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/features/subscriptions/presentation/subscriptions_screen.dart';
import 'package:expenso_v2/features/tags/presentation/tags_screen.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

/// Every secondary screen, on a real database holding long names and large
/// amounts, in the conditions most likely to break layouts. Fails on any
/// overflow or framework exception.
void main() {
  final screens = <String, Widget Function()>{
    'More': () => const Scaffold(body: MoreScreen()),
    'Bills': () => const BillsScreen(),
    'Subscriptions': () => const SubscriptionsScreen(),
    'Recurring': () => const RecurringScreen(),
    'Fixed deposits': () => const FixedDepositsScreen(),
    'FD calculator': () => const FdCalculatorScreen(),
    'Notification centre': () => const NotificationCenterScreen(),
    'Notification settings': () => const NotificationSettingsScreen(),
    'Security settings': () => const SecuritySettingsScreen(),
    'Finance settings': () => const FinanceSettingsScreen(),
    'About': () => const AboutScreen(),
    'Activity history': () => const AuditHistoryScreen(),
    'Tags': () => const TagsScreen(),
    'Merchants': () => const MerchantsScreen(),
    'Categories': () => const CategoriesScreen(),
    'Backup': () => const BackupScreen(),
    'Export': () => const ExportScreen(),
    'Reports': () => const ReportsScreen(),
    'PIN setup': () => const PinSetupScreen(),
    'Onboarding': () => const OnboardingScreen(),
  };

  Future<void> seed(dynamic db) async {
    final acct = await RealDbApp.seedAccount(
      db,
      name: 'Main current account with a rather long descriptive name',
      type: 'bank',
      opening: 98765432100,
    );
    final cats = await db.select(db.categories).get() as List;
    final food = cats.firstWhere((c) => c.name == 'Groceries').id as String;
    final txs = TransactionRepository(db);
    for (var i = 0; i < 6; i++) {
      await txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 123456789 + i,
          currencyCode: 'LKR',
          accountId: acct,
          categoryId: food,
          merchant: 'A supermarket with a very long trading name number $i',
          occurredAt: DateTime.now().subtract(Duration(days: i)),
        ),
      );
    }
    final recorder = PaymentRecorder(db, txs);
    await BillRepository(db, recorder).create(
      name: 'Quarterly water and sewerage charges for the main house',
      amountMinor: 45000000,
      currencyCode: 'LKR',
      dueDate: DateTime.now().add(const Duration(days: 3)),
      recurrence: Frequency.monthly,
      accountId: acct,
    );
    await SubscriptionRepository(db, recorder).create(
      name: 'Premium family streaming and music bundle',
      amountMinor: 250000,
      currencyCode: 'LKR',
      cycle: Frequency.monthly,
      nextRenewal: DateTime.now().add(const Duration(days: 5)),
      accountId: acct,
    );
    await FdRepository(db).create(
      institution: 'The National Savings and Development Bank of Sri Lanka',
      principalMinor: 500000000,
      currencyCode: 'LKR',
      rateBp: 1150,
      startDate: DateTime.now().subtract(const Duration(days: 30)),
      maturityDate: DateTime.now().add(const Duration(days: 335)),
      method: InterestMethod.compound,
    );
    expect(Currency.byCode('LKR').code, 'LKR');
  }

  final conditions =
      <String, ({Size size, double scale, Brightness b, bool reduced})>{
        'compact phone, 2x text': (
          size: const Size(320, 640),
          scale: 2.0,
          b: Brightness.light,
          reduced: false,
        ),
        'large phone, dark, reduced transparency': (
          size: const Size(430, 932),
          scale: 1.5,
          b: Brightness.dark,
          reduced: true,
        ),
        'tablet landscape': (
          size: const Size(1100, 700),
          scale: 1.0,
          b: Brightness.light,
          reduced: false,
        ),
      };

  for (final c in conditions.entries) {
    realDbTest('every screen lays out cleanly: ${c.key}', (tester) async {
      final failures = <String>[];
      for (final s in screens.entries) {
        final app = await RealDbApp.open(
          tester,
          size: c.value.size,
          brightness: c.value.b,
          textScale: c.value.scale,
          prefs: {if (c.value.reduced) 'reduce_transparency': true},
          routes: [GoRoute(path: '/', builder: (_, _) => s.value())],
          seed: seed,
          settleFully: false,
        );
        final e = tester.takeException();
        if (e != null) {
          final deep = e is FlutterError
              ? e.diagnostics.map((d) => d.toStringDeep()).join(' ')
              : e.toString();
          final where = RegExp(
            r'(lib/features/[\w/]+\.dart:\d+)',
          ).allMatches(Uri.decodeFull(deep)).map((m) => m.group(1)).toSet();
          failures.add(
            '${s.key}: ${deep.replaceAll('\n', ' ').substring(0, deep.length.clamp(0, 3000))} ${where.join(' ')}',
          );
        }
        if (find.text('Something went wrong').evaluate().isNotEmpty) {
          failures.add('${s.key}: shows an error state');
        }
        await app.close();
      }
      expect(failures, isEmpty, reason: c.key);
    });
  }
}
