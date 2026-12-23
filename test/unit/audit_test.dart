import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/audit.dart';
import 'package:expenso_v2/core/database/database_provider.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/audit/data/audit_repository.dart';
import 'package:expenso_v2/features/audit/domain/audit_describe.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/backup/data/backup_service.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late AuditRepository audit;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    audit = AuditRepository(db);
  });
  tearDown(() => db.close());

  Future<void> insert(
    String type,
    String id,
    String action,
    DateTime at, [
    String? detail,
  ]) => db
      .into(db.auditLogs)
      .insert(
        AuditLogsCompanion.insert(
          id: '${at.microsecondsSinceEpoch}$type$action$id',
          entityType: type,
          entityId: id,
          action: action,
          detail: Value(detail),
          createdAt: at,
        ),
      );

  Future<List<AuditLog>> list([
    AuditFilter f = const AuditFilter(),
    int n = 100,
  ]) => audit.watch(f, limit: n).first;

  group('viewer queries', () {
    setUp(() async {
      await insert(
        'transaction',
        't1',
        'create',
        DateTime(2026, 1, 1, 9),
        'expense',
      );
      await insert('account', 'a1', 'update', DateTime(2026, 2, 1, 9));
      await insert('security', 'app', 'pin_changed', DateTime(2026, 3, 1, 9));
      await insert(
        'backup',
        'app',
        'restore',
        DateTime(2026, 4, 1, 9),
        '12 rows',
      );
      await insert(
        'tag',
        'g1',
        'merge',
        DateTime(2026, 5, 1, 9),
        '3 transactions',
      );
    });

    test('newest first, read-only listing, paged', () async {
      final all = await list();
      expect(all.map((l) => l.entityType), [
        'tag',
        'backup',
        'security',
        'account',
        'transaction',
      ]);
      expect((await list(const AuditFilter(), 2)).length, 2);
      expect(await audit.count(), 5);
    });

    test('filter by group, several groups, date range and text', () async {
      expect(
        (await list(
          const AuditFilter(groups: {AuditGroup.security}),
        )).single.action,
        'pin_changed',
      );
      expect(
        (await list(
          const AuditFilter(
            groups: {AuditGroup.backup, AuditGroup.organisation},
          ),
        )).length,
        2,
      );
      expect(
        (await list(
          AuditFilter(
            from: DateTime(2026, 2, 1),
            to: DateTime(2026, 3, 31, 23, 59),
          ),
        )).length,
        2,
      );
      expect((await list(const AuditFilter(query: 'pin changed'))).length, 1);
      expect((await list(const AuditFilter(query: 'pin_changed'))).length, 1);
      expect((await list(const AuditFilter(query: '12 rows'))).length, 1);
      expect(await list(const AuditFilter(query: 'zzz')), isEmpty);
      // Combined filters are ANDed.
      expect(
        await list(
          const AuditFilter(query: 'merge', groups: {AuditGroup.security}),
        ),
        isEmpty,
      );
    });

    test('a % in the search text is not a wildcard', () async {
      expect(await list(const AuditFilter(query: '%')), isEmpty);
    });
  });

  test('references resolve existing records and report deleted ones', () async {
    final accounts = AccountRepository(db);
    final txs = TransactionRepository(db);
    final acct = await accounts.create(
      name: 'Wallet',
      type: 'cash',
      currency: Currency.lkr,
      openingBalanceMinor: 5000,
    );
    final cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == 'expense')
        .id;
    final id = await txs.add(
      TransactionInput(
        type: 'expense',
        amountMinor: 100,
        currencyCode: 'LKR',
        accountId: acct,
        categoryId: cat,
        merchant: 'Keells',
        occurredAt: DateTime(2026, 3, 1),
      ),
    );
    await txs.delete(id);
    final logs = await list();
    final refs = await audit.referencesFor(logs);
    final acctLog = logs.firstWhere((l) => l.entityType == 'account');
    expect(refs[acctLog.id]!.label, 'Wallet');
    expect(refs[acctLog.id]!.route, '/accounts/$acct');
    // Both transaction entries (create + delete) point at a record that is gone.
    for (final l in logs.where((l) => l.entityType == 'transaction')) {
      expect(refs.containsKey(l.id), isFalse);
    }
    expect(
      logs.where((l) => l.entityType == 'transaction').map((l) => l.action),
      containsAll(['create', 'delete']),
    );
  });

  group('describing entries', () {
    AuditLog log(String type, String action) => AuditLog(
      id: 'x',
      entityType: type,
      entityId: 'e',
      action: action,
      createdAt: DateTime(2026),
    );

    test('readable sentences, with safe fallbacks for unknown values', () {
      expect(
        describeActivity(log('transaction', 'delete')),
        'Transaction deleted',
      );
      expect(
        describeActivity(log('goal', 'contribute')),
        'Savings goal contribution added',
      );
      expect(describeActivity(log('security', 'pin_changed')), 'PIN changed');
      expect(describeActivity(log('backup', 'restore')), 'Backup restored');
      expect(
        describeActivity(log('backup', 'restore_failed')),
        contains('nothing was changed'),
      );
      expect(
        describeActivity(log('mystery_thing', 'do_it')),
        'Mystery thing do it',
      );
    });

    test('every entity type the app records belongs to a filter group', () {
      const used = [
        'transaction',
        'account',
        'budget',
        'goal',
        'savings_rule',
        'bill',
        'subscription',
        'recurring_rule',
        'fixed_deposit',
        'category',
        'merchant',
        'tag',
        'backup',
        'security',
        'profile',
      ];
      for (final t in used) {
        expect(AuditGroup.of(t), isNotNull, reason: t);
      }
    });

    test('records with a screen link to it', () {
      expect(routeFor('transaction', 'abc'), '/transactions/abc');
      expect(routeFor('bill', 'abc'), '/bills/abc');
      expect(routeFor('security', 'app'), isNull);
    });
  });

  group('events', () {
    late Directory dir;
    late SharedPreferences prefs;
    late BackupService backup;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('expenso_audit_');
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
      prefs = await SharedPreferences.getInstance();
      backup = BackupService(
        db,
        DirectoryReceiptStore(Directory('${dir.path}/receipts')),
        prefs,
        kdfIterations: 1000,
      );
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<List<String>> actions(String type) async =>
        (await db.select(db.auditLogs).get())
            .where((l) => l.entityType == type)
            .map((l) => l.action)
            .toList();

    test('restore is logged after the log itself is replaced', () async {
      await AccountRepository(db).create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 1000,
      );
      final bytes = await backup.createBackup();
      await backup.logBackupSaved(encrypted: false);
      await AccountRepository(db).create(
        name: 'Later',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 0,
      );
      await backup.restore(await backup.inspect(bytes));
      final backups = await actions('backup');
      expect(backups, [
        'restore',
      ]); // the restore replaced the log, then added itself
      final accountActions = await actions('account');
      expect(accountActions, [
        'create',
      ]); // only the backed-up account's history
      expect(
        (await db.select(db.auditLogs).get())
            .firstWhere((l) => l.action == 'restore')
            .detail,
        contains('rows'),
      );
    });

    test('creating a backup records whether it was encrypted', () async {
      await backup.logBackupSaved(encrypted: true);
      await backup.logBackupSaved(encrypted: false);
      final d = (await db.select(db.auditLogs).get())
          .map((l) => l.detail)
          .toSet();
      expect(d, {'encrypted', 'not encrypted'});
    });

    test('a failed restore is logged and changes nothing', () async {
      await AccountRepository(db).create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 1000,
      );
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      ((doc['tables'] as Map)['accounts'] as List).first['bogus_column'] = 1;
      final preview = await backup.inspect(
        Uint8List.fromList(utf8.encode(jsonEncode(doc))),
      );
      await expectLater(
        backup.restore(preview),
        throwsA(isA<BackupException>()),
      );
      expect(await actions('backup'), ['restore_failed']);
      expect((await db.select(db.accounts).get()).length, 1);
    });

    test('clearing financial data restarts the log with that event', () async {
      await AccountRepository(db).create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 1000,
      );
      await backup.clearFinancialData();
      final all = await db.select(db.auditLogs).get();
      expect(all.map((l) => l.action), ['clear_financial_data']);
    });

    test(
      'regional profile changes are logged without personal details',
      () async {
        final repo = ProfileRepository(db);
        await repo.save(
          name: 'Jane Doe',
          email: 'jane@example.com',
          currencyCode: 'LKR',
          weekStartDay: 1,
        );
        await repo.save(
          name: 'Jane Q Doe',
          email: 'new@example.com',
          currencyCode: 'USD',
          weekStartDay: 1,
        );
        await repo.save(
          name: 'Jane Q Doe',
          email: 'new@example.com',
          currencyCode: 'USD',
          weekStartDay: 1,
        ); // nothing regional changed
        final rows = (await db.select(db.auditLogs).get())
            .where((l) => l.entityType == 'profile')
            .toList();
        expect(rows.length, 1);
        expect(rows.single.detail, 'primary currency LKR -> USD');
        for (final l in await db.select(db.auditLogs).get()) {
          expect('${l.detail}'.contains('Jane'), isFalse);
          expect('${l.detail}'.contains('example.com'), isFalse);
        }
      },
    );

    test('auditEvent never throws, even if the table is unavailable', () async {
      final broken = AppDatabase.forTesting(NativeDatabase.memory());
      await broken.customStatement('SELECT 1');
      await broken.customStatement('DROP TABLE audit_logs');
      await broken.auditEvent('security', 'pin_set'); // must not throw
      await broken.close();
    });
  });

  group('security events', () {
    late ProviderContainer c;
    late MemorySecretStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      store = MemorySecretStore();
      c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          secretStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(c.dispose);
    });

    Future<List<String>> events() async {
      await pumpEventQueue(); // audit writes are fire-and-forget
      return (await db.select(db.auditLogs).get())
          .where((l) => l.entityType == 'security')
          .map((l) => l.action)
          .toList();
    }

    test('PIN, biometric and auto-lock changes are logged', () async {
      final s = c.read(sessionProvider.notifier);
      await c.read(pinServiceProvider).setPin('482913');
      await s.enableLock();
      await s.setBiometrics(true);
      await s.setAutoLockSeconds(300);
      await s.setAutoLockSeconds(300); // unchanged: not logged again
      await c.read(pinServiceProvider).setPin('735204');
      await s.enableLock();
      await s.setBiometrics(false);
      await s.disableLock();
      expect(await events(), [
        'pin_set',
        'biometrics_enabled',
        'auto_lock_changed',
        'pin_changed',
        'biometrics_disabled',
        'pin_removed',
      ]);
    });

    test('recovery reset is distinguishable from a normal removal', () async {
      final s = c.read(sessionProvider.notifier);
      await c.read(pinServiceProvider).setPin('482913');
      await s.enableLock();
      await s.disableLock(viaRecovery: true);
      expect(await events(), ['pin_set', 'pin_reset_via_recovery']);
    });

    test(
      'erasing everything leaves a log that starts with that event',
      () async {
        final s = c.read(sessionProvider.notifier);
        await c.read(pinServiceProvider).setPin('482913');
        await s.enableLock();
        await s.eraseEverything();
        expect(await events(), ['reset_all_data']);
      },
    );

    test('no PIN, password, hash or key ever reaches the log', () async {
      final s = c.read(sessionProvider.notifier);
      await c.read(pinServiceProvider).setPin('482913');
      await s.enableLock();
      await c
          .read(credentialServiceProvider)
          .set('me@example.com', 'S3cret-pass!');
      await s.setBiometrics(true);
      await s.setAutoLockSeconds(120);
      await s.disableLock(viaRecovery: true);
      await pumpEventQueue();
      final dump = (await db.select(db.auditLogs).get())
          .map((l) => '${l.entityType}|${l.entityId}|${l.action}|${l.detail}')
          .join('\n');
      for (final secret in [
        '482913',
        'S3cret',
        'me@example.com',
        ...store.data.values,
      ]) {
        expect(dump.contains(secret), isFalse, reason: secret);
      }
    });
  });
}
