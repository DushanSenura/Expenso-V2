import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  AccountsCompanion acct(String id) => AccountsCompanion.insert(
    id: id,
    name: id,
    type: 'cash',
    currencyCode: 'LKR',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('inserts and reads accounts', () async {
    await db.into(db.accounts).insert(acct('a1'));
    expect((await db.select(db.accounts).get()).single.id, 'a1');
  });

  test('foreign keys are enforced', () async {
    await db.customStatement('SELECT 1'); // force open + beforeOpen
    expect(
      () => db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 't1',
              type: 'expense',
              amountMinor: 100,
              currencyCode: 'LKR',
              accountId: 'missing',
              occurredAt: DateTime(2026),
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ),
      throwsA(isA<Exception>()),
    );
  });

  test('non-positive amounts are rejected', () async {
    await db.into(db.accounts).insert(acct('a1'));
    expect(
      () => db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 't2',
              type: 'expense',
              amountMinor: 0,
              currencyCode: 'LKR',
              accountId: 'a1',
              occurredAt: DateTime(2026),
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ),
      throwsA(isA<Exception>()),
    );
  });
}
