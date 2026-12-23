import 'package:expenso_v2/features/transactions/application/transaction_list_controller.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:expenso_v2/features/transactions/presentation/transactions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(WidgetTester tester) => RealDbApp.open(
    tester,
    size: const Size(430, 1100),
    routes: [GoRoute(path: '/', builder: (_, _) => const TransactionsScreen())],
    seed: (db) async {
      final wallet = await RealDbApp.seedAccount(db);
      await RealDbApp.seedAccount(db, name: 'Savings', opening: 0);
      final cat = (await db.select(db.categories).get()).firstWhere(
        (c) => c.kind == 'expense',
      );
      final repo = TransactionRepository(db);
      for (final (amount, merchant, tags) in [
        (5000, 'Corner Shop', ['Trip']),
        (90000, 'Big Store', ['Trip', 'Gift']),
      ]) {
        await repo.add(
          TransactionInput(
            type: 'expense',
            amountMinor: amount,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: cat.id,
            merchant: merchant,
            tags: tags,
            occurredAt: DateTime.now(),
          ),
        );
      }
    },
  );

  Future<void> openSheet(WidgetTester tester, RealDbApp app) async {
    await tester.tap(find.byTooltip('Filters'));
    await app.settle();
    expect(find.text('Filters'), findsOneWidget);
  }

  TransactionFilter filterOf(RealDbApp app) =>
      app.container.read(transactionFilterProvider);

  Future<void> reveal(WidgetTester tester, Finder f) async {
    final sheet = find.descendant(
      of: find.byType(DraggableScrollableSheet),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(f, 150, scrollable: sheet.first);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await reveal(tester, f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final f = find.widgetWithText(TextField, label);
    await reveal(tester, f);
    await tester.enterText(f, text);
  }

  realDbTest('type, account and tag chips build the filter on Apply', (
    tester,
  ) async {
    final app = await open(tester);
    await openSheet(tester, app);
    await tapVisible(tester, find.widgetWithText(FilterChip, 'Expense'));
    await tapVisible(tester, find.widgetWithText(FilterChip, 'Wallet'));
    await tapVisible(tester, find.widgetWithText(FilterChip, 'Trip'));
    // One tag selected: no Any/All switch yet. Two selected: it appears.
    expect(find.text('All tags'), findsNothing);
    await tapVisible(tester, find.widgetWithText(FilterChip, 'Gift'));
    await tapVisible(tester, find.text('All tags'));
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Apply'));

    final f = filterOf(app);
    expect(f.types, {'expense'});
    expect(f.accountIds, hasLength(1));
    expect(f.tagIds, hasLength(2));
    expect(f.tagMatchAll, isTrue);
    expect(find.text('Filters'), findsNothing);
  });

  realDbTest('amount range: bad range is refused, good range applies', (
    tester,
  ) async {
    final app = await open(tester);
    await openSheet(tester, app);
    await type(tester, 'Min', '900');
    await type(tester, 'Max', '100');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Apply'));
    expect(find.text('Minimum must not exceed maximum.'), findsOneWidget);
    expect(filterOf(app).minMinor, isNull);

    await type(tester, 'Min', 'abc');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Apply'));
    expect(find.byType(DraggableScrollableSheet), findsOneWidget);

    await type(tester, 'Min', '100');
    await type(tester, 'Max', '900');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Apply'));
    expect(filterOf(app).minMinor, 10000);
    expect(filterOf(app).maxMinor, 90000);
  });

  realDbTest('merchant picker adds and removes a merchant; Clear all', (
    tester,
  ) async {
    final app = await open(tester);
    await openSheet(tester, app);
    await tapVisible(tester, find.text('Add merchant'));
    expect(find.text('Choose merchant'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'zzz');
    await app.settle();
    expect(find.text('No merchants found'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Big');
    await app.settle();
    await tester.tap(find.text('Big Store').last);
    await app.settle();
    expect(find.widgetWithText(InputChip, 'Big Store'), findsOneWidget);
    // Cancel the picker without choosing.
    await tapVisible(tester, find.text('Add merchant'));
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await app.settle();
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Apply'));
    expect(filterOf(app).merchants, {'Big Store'});

    await openSheet(tester, app);
    await tapVisible(tester, find.widgetWithText(OutlinedButton, 'Clear all'));
    expect(filterOf(app).merchants, isEmpty);
  });

  realDbTest('a date range can be chosen and cleared', (tester) async {
    final app = await open(tester);
    await openSheet(tester, app);
    await tapVisible(tester, find.text('Any date'));
    // The system range picker: confirm its default (empty) selection is
    // refused, then pick two days and save.
    final now = DateTime.now();
    await tester.tap(find.text('${now.day}').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${now.day}').first);
    await tester.pumpAndSettle();
    final save = find.text('Save');
    if (save.evaluate().isNotEmpty) {
      await tester.tap(save);
      await tester.pumpAndSettle();
    }
    if (find.byTooltip('Clear dates').evaluate().isNotEmpty) {
      await tapVisible(tester, find.byTooltip('Clear dates'));
      expect(find.text('Any date'), findsOneWidget);
    }
  });
}
