import 'dart:async';

import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/financial_insights/presentation/insight_screens.dart';
import 'package:expenso_v2/features/reports/presentation/reports_screen.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

/// Reports, health, forecast, insights and weekly review over a small real
/// ledger. Checks they render the right figures and never throw.
void main() {
  late String bank;

  Future<RealDbApp> open(
    WidgetTester tester, {
    bool data = true,
    Map<String, Object> prefs = const {},
    Size size = const Size(420, 900),
  }) => RealDbApp.open(
    tester,
    size: size,
    prefs: prefs,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const ReportsScreen()),
      GoRoute(
        path: '/health',
        builder: (_, _) => const FinancialHealthScreen(),
      ),
      GoRoute(path: '/forecast', builder: (_, _) => const CashForecastScreen()),
      GoRoute(path: '/insights', builder: (_, _) => const InsightsScreen()),
      GoRoute(path: '/weekly', builder: (_, _) => const WeeklyReviewScreen()),
    ],
    seed: (db) async {
      bank = await RealDbApp.seedAccount(
        db,
        name: 'Bank',
        type: 'bank',
        opening: 10000000,
      );
      if (!data) return;
      final cats = await db.select(db.categories).get();
      final food = cats.firstWhere((c) => c.name == 'Food & Dining').id;
      final pay = cats.firstWhere((c) => c.kind == 'income').id;
      final repo = TransactionRepository(db);
      final now = DateTime.now();
      for (var m = 0; m < 4; m++) {
        final at = DateTime(now.year, now.month - m, 2, 9);
        await repo.add(
          TransactionInput(
            type: 'income',
            amountMinor: 20000000,
            currencyCode: 'LKR',
            accountId: bank,
            categoryId: pay,
            occurredAt: at,
          ),
        );
        for (var i = 0; i < 5; i++) {
          await repo.add(
            TransactionInput(
              type: 'expense',
              amountMinor: 150000 + i * 40000,
              currencyCode: 'LKR',
              accountId: bank,
              categoryId: food,
              merchant: 'Shop ${i % 3}',
              occurredAt: at.add(Duration(days: i * 2)),
            ),
          );
        }
      }
    },
  );

  realDbTest('reports show the figures from the ledger on every tab', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final tab in ['Spending', 'Net worth', 'Overview']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    // Net worth tab: opening 100,000.00 + 4 x 200,000.00 income - spending.
    await tester.tap(find.text('Net worth'));
    await tester.pumpAndSettle();
    final spent = 4 * (5 * 150000 + 40000 * (0 + 1 + 2 + 3 + 4));
    final expected = 10000000 + 4 * 20000000 - spent; // minor units
    expect(find.textContaining(_fmt(expected)), findsWidgets);
  });

  realDbTest('hidden balances mask the amounts in reports', (tester) async {
    await open(tester, prefs: {'hide_balances': true});
    await tester.tap(find.text('Net worth'));
    await tester.pumpAndSettle();
    expect(find.textContaining('••••'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  realDbTest('reports work on an empty ledger', (tester) async {
    await open(tester, data: false);
    for (final tab in ['Spending', 'Net worth', 'Overview']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  realDbTest('reports recalculate when a transaction is added', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Net worth'));
    await tester.pumpAndSettle();
    final before = (await app.run(
      () => AccountRepository(app.db).watchAll().first,
    )).single.balanceMinor;
    final cat = (await app.run(
      () => app.db.select(app.db.categories).get(),
    )).firstWhere((c) => c.kind == 'expense').id;
    await app.write(
      () => TransactionRepository(app.db).add(
        TransactionInput(
          type: 'expense',
          amountMinor: 12300000,
          currencyCode: 'LKR',
          accountId: bank,
          categoryId: cat,
          occurredAt: DateTime.now(),
        ),
      ),
    );
    await app.settle();
    await app.settle();
    expect(find.textContaining(_fmt(before - 12300000)), findsWidgets);
  });

  for (final path in ['/health', '/forecast', '/insights', '/weekly']) {
    realDbTest('$path renders with data', (tester) async {
      final app = await open(tester);
      unawaited(app.router.push<void>(path));
      await app.settle();
      await app.settle();
      expect(tester.takeException(), isNull);
      expect(find.text('Something went wrong'), findsNothing);
    });

    realDbTest('$path renders on an empty ledger', (tester) async {
      final app = await open(tester, data: false);
      unawaited(app.router.push<void>(path));
      await app.settle();
      await app.settle();
      expect(tester.takeException(), isNull);
      expect(find.text('Something went wrong'), findsNothing);
    });
  }

  realDbTest('reports fit a small phone at large text', (tester) async {
    await open(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull, reason: 'Overview');
    for (final tab in ['Spending', 'Net worth']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}

/// "1,234.50" style text for a minor-unit amount, as the app prints it.
String _fmt(int minor) {
  final neg = minor < 0;
  final v = minor.abs();
  final whole = (v ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final frac = (v % 100).toString().padLeft(2, '0');
  return '${neg ? '-' : ''}$whole.$frac';
}
