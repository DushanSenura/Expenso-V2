import 'dart:convert';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/export/domain/csv_export.dart';
import 'package:expenso_v2/features/export/domain/pdf_report.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('csv escaping', () {
    test('quotes, commas, newlines and formula injection', () {
      expect(csvText(null), '');
      expect(csvText('plain'), 'plain');
      expect(csvText('a,b'), '"a,b"');
      expect(csvText('say "hi"'), '"say ""hi"""');
      expect(csvText('two\nlines'), '"two\nlines"');
      expect(csvText('=HYPERLINK("http://x")'), '"\'=HYPERLINK(""http://x"")"');
      expect(csvText('+1'), "'+1");
      expect(csvText('-cmd'), "'-cmd");
      expect(csvText('@SUM(A1)'), "'@SUM(A1)");
      expect(csvText('\tTab'), "'\tTab");
      expect(csvText('ok-dash'), 'ok-dash');
    });
  });

  group('transaction export end to end', () {
    late AppDatabase db;
    late TransactionRepository txs;
    late String a, b, food, fun, salary;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.seedDefaultCategories();
      final accounts = AccountRepository(db);
      txs = TransactionRepository(db);
      a = await accounts.create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 0,
      );
      b = await accounts.create(
        name: 'USD wallet',
        type: 'cash',
        currency: Currency.usd,
        openingBalanceMinor: 0,
      );
      final cats = await db.select(db.categories).get();
      food = cats.firstWhere((c) => c.name == 'Groceries').id;
      fun = cats.firstWhere((c) => c.name == 'Entertainment').id;
      salary = cats.firstWhere((c) => c.name == 'Salary').id;
    });
    tearDown(() => db.close());

    test('rows, splits, tags, cross-currency amounts and filters', () async {
      await txs.add(
        TransactionInput(
          type: 'income',
          amountMinor: 500000,
          currencyCode: 'LKR',
          accountId: a,
          categoryId: salary,
          occurredAt: DateTime(2026, 3, 1, 9),
          description: '=cmd|calc',
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 123456,
          currencyCode: 'LKR',
          accountId: a,
          occurredAt: DateTime(2026, 3, 2, 18),
          merchant: 'Keells, Colombo',
          tags: const ['weekly', 'food'],
          splits: [SplitInput(food, 100000), SplitInput(fun, 23456)],
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'transfer',
          amountMinor: 30000,
          currencyCode: 'LKR',
          accountId: a,
          toAccountId: b,
          toAmountMinor: 100,
          occurredAt: DateTime(2026, 3, 3),
        ),
      );

      final rows = await txs.fetchAll(const TransactionFilter());
      expect(rows.length, 3);
      final bytes = buildTransactionsCsv(
        rows: rows,
        accountNames: {a: 'Main', b: 'USD wallet'},
        categoryNames: {
          food: 'Groceries',
          fun: 'Entertainment',
          salary: 'Salary',
        },
        accountCurrencies: {a: 'LKR', b: 'USD'},
      );
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]); // BOM
      final text = utf8.decode(bytes.skip(3).toList());
      final lines = text.trim().split('\r\n');
      expect(lines.first, startsWith('Date,Type,Amount,Currency'));
      expect(lines.length, 4);
      // Newest first: transfer, expense, income.
      expect(lines[1], contains('transfer,300.00,LKR,Main,USD wallet,1.00'));
      expect(lines[2], contains('expense,1234.56,LKR,Main'));
      expect(lines[2], contains('"Keells, Colombo"'));
      expect(lines[2], contains('Groceries: 1000.00; Entertainment: 234.56'));
      expect(lines[2], contains('food; weekly').or(contains('weekly; food')));
      expect(lines[3], contains("'=cmd|calc")); // formula neutralised

      final onlyIncome = await txs.fetchAll(
        const TransactionFilter(types: {'income'}),
      );
      expect(onlyIncome.length, 1);
      final ranged = await txs.fetchAll(
        TransactionFilter(
          from: DateTime(2026, 3, 2),
          to: DateTime(2026, 3, 2, 23, 59),
        ),
      );
      expect(ranged.single.tx.type, 'expense');
      expect(
        (await txs.fetchAll(const TransactionFilter(query: 'keells'))).length,
        1,
      );
    });
  });

  test('pdf report builds a valid, branded document', () async {
    final data = ReportPdfData(
      title: 'Monthly report',
      from: DateTime(2026, 3, 1),
      to: DateTime(2026, 3, 31),
      currency: Currency.inr,
      generatedAt: DateTime(2026, 3, 31, 20),
      income: 1000000,
      expense: 400000,
      savingsRate: 0.6,
      categories: const [
        PdfLine('Groceries', 250000),
        PdfLine('Transport', 150000),
      ],
      merchants: const [PdfLine('Keells', 120000, note: '5')],
      accounts: const [PdfLine('Main', 800000)],
      assets: 800000,
      liabilities: 0,
      budgets: const [PdfBudgetLine('Food', 250000, 300000)],
    );
    final bytes = await buildReportPdf(data);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1500));
    expect(
      pdfMoney(123456, Currency.inr),
      'INR 1,234.56',
    ); // code, not the rupee glyph
    // Empty data must still produce a document.
    final empty = await buildReportPdf(
      ReportPdfData(
        title: 'Empty',
        from: DateTime(2026, 1, 1),
        to: DateTime(2026, 1, 31),
        currency: Currency.lkr,
        generatedAt: DateTime(2026, 2, 1),
        income: 0,
        expense: 0,
        categories: const [],
        merchants: const [],
        accounts: const [],
        assets: 0,
        liabilities: 0,
        budgets: const [],
      ),
    );
    expect(String.fromCharCodes(empty.take(5)), '%PDF-');
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
