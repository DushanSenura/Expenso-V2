import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/ids.dart';

class AccountType {
  const AccountType._();
  static const all = {
    'cash': 'Cash wallet',
    'savings': 'Savings account',
    'current': 'Current account',
    'bank': 'Bank account',
    'creditCard': 'Credit card',
    'digitalWallet': 'Digital wallet',
    'investment': 'Investment account',
    'other': 'Other',
  };
  static String label(String key) => all[key] ?? key;
  static bool isLiabilityByDefault(String key) => key == 'creditCard';
}

class AccountWithBalance {
  const AccountWithBalance(this.account, this.balanceMinor);
  final Account account;
  final int balanceMinor;
  Currency get currency => Currency.byCode(account.currencyCode);
  Money get balance => Money(balanceMinor, currency);
}

/// Ledger strategy: balance = opening balance + income - expenses
/// - transfers out + transfers in (credited amount). Computed in SQL; there
/// is no stored balance to drift out of sync.
const _balanceSql = '''
SELECT a.*, (
  a.opening_balance_minor
  + COALESCE((SELECT SUM(t.amount_minor) FROM transactions t
              WHERE t.account_id = a.id AND t.type = 'income'), 0)
  - COALESCE((SELECT SUM(t.amount_minor) FROM transactions t
              WHERE t.account_id = a.id AND t.type IN ('expense','transfer')), 0)
  + COALESCE((SELECT SUM(COALESCE(t.to_amount_minor, t.amount_minor))
              FROM transactions t
              WHERE t.to_account_id = a.id AND t.type = 'transfer'), 0)
) AS balance_minor
FROM accounts a
''';

class AccountRepository {
  AccountRepository(this._db);
  final AppDatabase _db;

  Stream<List<AccountWithBalance>> watchAll({bool includeArchived = false}) {
    return _db
        .customSelect(
          '$_balanceSql ${includeArchived ? '' : 'WHERE a.is_archived = 0'} '
          'ORDER BY a.is_archived, a.sort_order, a.created_at',
          readsFrom: {_db.accounts, _db.transactions},
        )
        .watch()
        .map(
          (rows) => [
            for (final r in rows)
              AccountWithBalance(
                _db.accounts.map(r.data),
                r.read<int>('balance_minor'),
              ),
          ],
        );
  }

  Stream<AccountWithBalance?> watchOne(String id) => watchAll(
    includeArchived: true,
  ).map((l) => l.where((a) => a.account.id == id).firstOrNull);

  /// Lifetime income and expense for one account. Transfers are excluded so
  /// moving money between accounts never counts as income or spending.
  Stream<({int income, int expense})> watchTotals(String id) => _db
      .customSelect(
        "SELECT COALESCE(SUM(CASE WHEN type='income' THEN amount_minor END),0) AS i, "
        "COALESCE(SUM(CASE WHEN type='expense' THEN amount_minor END),0) AS e "
        'FROM transactions WHERE account_id = ?',
        variables: [Variable.withString(id)],
        readsFrom: {_db.transactions},
      )
      .watchSingle()
      .map((r) => (income: r.read<int>('i'), expense: r.read<int>('e')));

  Future<String> create({
    required String name,
    required String type,
    required Currency currency,
    required int openingBalanceMinor,
    String? institution,
    bool? isLiability,
    bool includeInTotals = true,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const FinanceException('Enter an account name.');
    final id = newId();
    final now = DateTime.now();
    await _db.transaction(() async {
      await _requireUniqueName(trimmed);
      final maxOrder =
          await (_db.select(_db.accounts)
                ..orderBy([(a) => OrderingTerm.desc(a.sortOrder)])
                ..limit(1))
              .get();
      await _db
          .into(_db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: id,
              name: trimmed,
              type: type,
              currencyCode: currency.code,
              openingBalanceMinor: Value(openingBalanceMinor),
              institution: Value(institution),
              isLiability: Value(
                isLiability ?? AccountType.isLiabilityByDefault(type),
              ),
              includeInTotals: Value(includeInTotals),
              sortOrder: Value(
                maxOrder.isEmpty ? 0 : maxOrder.first.sortOrder + 1,
              ),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('account', id, 'create');
    });
    return id;
  }

  /// Two live accounts with the same name are indistinguishable in every
  /// picker. Archived accounts do not count, so a name can be reused.
  Future<void> _requireUniqueName(String name, {String? exceptId}) async {
    final clash =
        await (_db.select(_db.accounts)
              ..where(
                (a) =>
                    a.isArchived.equals(false) &
                    a.name.lower().equals(name.toLowerCase()) &
                    (exceptId == null
                        ? const Constant(true)
                        : a.id.equals(exceptId).not()),
              )
              ..limit(1))
            .get();
    if (clash.isNotEmpty) {
      throw FinanceException('An account named "$name" already exists.');
    }
  }

  /// Edits descriptive fields. Currency and opening balance are not editable
  /// here: use [adjustOpeningBalance] so the change is audited.
  Future<void> update(
    String id, {
    required String name,
    required String type,
    String? institution,
    required bool isLiability,
    required bool includeInTotals,
  }) async {
    if (name.trim().isEmpty) {
      throw const FinanceException('Enter an account name.');
    }
    await _db.transaction(() async {
      await _requireUniqueName(name.trim(), exceptId: id);
      await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(
          name: Value(name.trim()),
          type: Value(type),
          institution: Value(institution),
          isLiability: Value(isLiability),
          includeInTotals: Value(includeInTotals),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('account', id, 'update');
    });
  }

  Future<void> adjustOpeningBalance(String id, int newMinor) async {
    await _db.transaction(() async {
      final acct = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(id))).getSingle();
      await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(
          openingBalanceMinor: Value(newMinor),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit(
        'account',
        id,
        'adjust_opening_balance',
        '${acct.openingBalanceMinor} -> $newMinor (${acct.currencyCode} minor units)',
      );
    });
  }

  /// Archives keep all history; archived accounts are hidden from pickers.
  Future<void> setArchived(String id, bool archived) async {
    await _db.transaction(() async {
      await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(
          isArchived: Value(archived),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('account', id, archived ? 'archive' : 'unarchive');
    });
  }

  Future<void> reorder(List<String> orderedIds) async {
    await _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.accounts)
              ..where((a) => a.id.equals(orderedIds[i])))
            .write(AccountsCompanion(sortOrder: Value(i)));
      }
    });
  }
}

final accountRepositoryProvider = Provider(
  (ref) => AccountRepository(ref.watch(appDatabaseProvider)),
);

final accountsProvider = StreamProvider<List<AccountWithBalance>>(
  (ref) => ref.watch(accountRepositoryProvider).watchAll(),
);

final allAccountsProvider = StreamProvider<List<AccountWithBalance>>(
  (ref) => ref.watch(accountRepositoryProvider).watchAll(includeArchived: true),
);

final accountTotalsProvider =
    StreamProvider.family<({int income, int expense}), String>(
      (ref, id) => ref.watch(accountRepositoryProvider).watchTotals(id),
    );

final accountProvider = StreamProvider.family<AccountWithBalance?, String>(
  (ref, id) => ref.watch(accountRepositoryProvider).watchOne(id),
);
