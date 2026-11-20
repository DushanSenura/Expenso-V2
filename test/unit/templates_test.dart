import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/features/transactions/data/template_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TemplateRepository repo;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = TemplateRepository(db);
  });
  tearDown(() => db.close());

  test(
    'saves, lists alphabetically, and deletes quick entries without posting anything',
    () async {
      await repo.add(
        name: 'Morning coffee',
        type: 'expense',
        currencyCode: 'LKR',
        amountMinor: 45000,
        merchant: ' Cafe ',
      );
      final id = await repo.add(
        name: 'Bus fare',
        type: 'expense',
        currencyCode: 'LKR',
      );
      final list = await repo.watchAll().first;
      expect(list.map((t) => t.name), ['Bus fare', 'Morning coffee']);
      expect(list.last.merchant, 'Cafe');
      expect(list.first.amountMinor, isNull);
      expect(
        await db.select(db.transactions).get(),
        isEmpty,
      ); // templates never post
      await repo.delete(id);
      expect((await repo.watchAll().first).length, 1);
    },
  );

  test('validation', () async {
    await repo.add(name: 'Coffee', type: 'expense', currencyCode: 'LKR');
    expect(
      () => repo.add(name: ' ', type: 'expense', currencyCode: 'LKR'),
      throwsA(isA<FinanceException>()),
    );
    expect(
      () => repo.add(name: 'coffee', type: 'expense', currencyCode: 'LKR'),
      throwsA(isA<FinanceException>()),
    );
    expect(
      () => repo.add(name: 'x', type: 'transfer', currencyCode: 'LKR'),
      throwsA(isA<FinanceException>()),
    );
    expect(
      () => repo.add(
        name: 'y',
        type: 'income',
        currencyCode: 'LKR',
        amountMinor: 0,
      ),
      throwsA(isA<FinanceException>()),
    );
  });
}
