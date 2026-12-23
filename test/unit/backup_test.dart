import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/core/services/receipt_cipher.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/backup/data/backup_service.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late Directory dir;
  late DirectoryReceiptStore receipts;
  late SharedPreferences prefs;
  late BackupService backup;
  late AccountRepository accounts;
  late TransactionRepository txs;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    dir = await Directory.systemTemp.createTemp('expenso_test_');
    receipts = DirectoryReceiptStore(Directory('${dir.path}/receipts'));
    SharedPreferences.setMockInitialValues({
      'theme_mode': 'dark',
      'notif_enabled_bills': false,
      'pin_hash': 'SECRET-HASH',
      'lock_enabled': true,
      'biometrics_enabled': true,
    });
    prefs = await SharedPreferences.getInstance();
    backup = BackupService(db, receipts, prefs, kdfIterations: 1000);
    accounts = AccountRepository(db);
    txs = TransactionRepository(db);
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<String> seed({bool withReceipt = false}) async {
    final a = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 100000,
    );
    final cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == 'expense')
        .id;
    String? file;
    if (withReceipt) {
      file = await receipts.save(Uint8List.fromList([1, 2, 3, 4]));
    }
    await txs.add(
      TransactionInput(
        type: 'expense',
        amountMinor: 2500,
        currencyCode: 'LKR',
        accountId: a,
        categoryId: cat,
        occurredAt: DateTime(2026, 3, 1),
        merchant: 'Keells',
        tags: const ['food'],
        receiptFile: file,
      ),
    );
    return a;
  }

  /// Row counts must be identical except audit_logs, which gains exactly the
  /// one event describing the (failed) restore.
  void expectOnlyAuditGrew(Map<String, int> now, Map<String, int> before) {
    expect(now['audit_logs'], before['audit_logs']! + 1);
    expect({...now}..remove('audit_logs'), {...before}..remove('audit_logs'));
  }

  Future<Map<String, int>> counts() async => {
    for (final t in db.allTables)
      t.actualTableName:
          (await db
                  .customSelect('SELECT COUNT(*) c FROM "${t.actualTableName}"')
                  .getSingle())
              .read<int>('c'),
  };

  test(
    'backup then restore reproduces all data, balances and receipts',
    () async {
      final acct = await seed(withReceipt: true);
      final before = await counts();
      final balBefore = (await accounts.watchAll().first).single.balanceMinor;
      final bytes = await backup.createBackup();

      // Change everything, then restore.
      await backup.clearFinancialData();
      await seed();
      expect(await db.select(db.transactions).get().then((l) => l.length), 1);
      expect((await receipts.list()), isEmpty);

      final preview = await backup.inspect(bytes);
      expect(preview.receiptCount, 1);
      expect(preview.wasEncrypted, isFalse);
      expect(preview.tableCounts['transactions'], 1);
      final result = await backup.restore(preview);
      expect(result.receipts, 1);
      // Everything is reproduced; the only addition is the restore event.
      expectOnlyAuditGrew(await counts(), before);
      expect((await accounts.watchAll().first).single.balanceMinor, balBefore);
      expect((await accounts.watchAll().first).single.account.id, acct);
      final tx = (await db.select(db.transactions).get()).single;
      expect(
        await receipts.read(tx.receiptFile!),
        Uint8List.fromList([1, 2, 3, 4]),
      );
      final detail = await txs.getDetail(tx.id);
      expect(detail.tagNames, ['food']);
    },
  );

  test(
    'receipts round-trip through a backup between encrypted stores',
    () async {
      // Phone A stores receipts encrypted with its key; the backup carries the
      // image itself (the backup file has its own protection), and phone B
      // stores it again under its own, different key.
      final a = DirectoryReceiptStore(
        Directory('${dir.path}/ra'),
        cipher: await ReceiptCipher.fromDatabaseKey('11' * 32),
      );
      final b = DirectoryReceiptStore(
        Directory('${dir.path}/rb'),
        cipher: await ReceiptCipher.fromDatabaseKey('22' * 32),
      );
      final image = Uint8List.fromList(List.generate(500, (i) => i % 256));
      final name = await a.save(image);
      await accounts.create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 1000,
      );
      final acct = (await db.select(db.accounts).get()).single.id;
      final cat = (await db.select(db.categories).get())
          .firstWhere((c) => c.kind == 'expense')
          .id;
      await txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 100,
          currencyCode: 'LKR',
          accountId: acct,
          categoryId: cat,
          receiptFile: name,
          occurredAt: DateTime(2026, 3, 1),
        ),
      );
      final bytes = await BackupService(
        db,
        a,
        prefs,
        kdfIterations: 1000,
      ).createBackup();

      final target = BackupService(db, b, prefs, kdfIterations: 1000);
      await target.restore(await target.inspect(bytes));
      expect(await b.read(name), image);
      expect(
        ReceiptCipher.isEncrypted(
          File('${dir.path}/rb/$name').readAsBytesSync(),
        ),
        isTrue,
      );
    },
  );

  test(
    'preferences are restored but lock and PIN secrets never leave the device',
    () async {
      await seed();
      final bytes = await backup.createBackup();
      final text = utf8.decode(bytes);
      expect(text.contains('SECRET-HASH'), isFalse);
      expect(text.contains('pin_hash'), isFalse);
      expect(text.contains('lock_enabled'), isFalse);
      expect(text.contains('biometrics'), isFalse);
      await prefs.setString('theme_mode', 'light');
      await backup.restore(await backup.inspect(bytes));
      expect(prefs.getString('theme_mode'), 'dark');
      expect(prefs.getBool('notif_enabled_bills'), false);
      expect(prefs.getString('pin_hash'), 'SECRET-HASH'); // untouched
    },
  );

  test(
    'encrypted backups need the right password and detect tampering',
    () async {
      await seed();
      final bytes = await backup.createBackup(password: 'correct horse');
      expect(backup.isEncrypted(bytes), isTrue);
      expect(utf8.decode(bytes).contains('Keells'), isFalse); // ciphertext only
      await expectLater(backup.inspect(bytes), throwsA(isA<BackupException>()));
      await expectLater(
        backup.inspect(bytes, password: 'wrong'),
        throwsA(isA<BackupException>()),
      );
      final ok = await backup.inspect(bytes, password: 'correct horse');
      expect(ok.wasEncrypted, isTrue);
      expect(ok.tableCounts['transactions'], 1);

      final env = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final ct = base64Decode(env['cipherText'] as String);
      ct[0] ^= 0xFF;
      env['cipherText'] = base64Encode(ct);
      await expectLater(
        backup.inspect(
          Uint8List.fromList(utf8.encode(jsonEncode(env))),
          password: 'correct horse',
        ),
        throwsA(isA<BackupException>()),
      );
    },
  );

  test('invalid files are rejected with clear errors', () async {
    Future<void> bad(String text) => expectLater(
      backup.inspect(Uint8List.fromList(utf8.encode(text))),
      throwsA(isA<BackupException>()),
    );
    await bad('not json');
    await bad('[]');
    await bad('{"expenso":"something-else"}');
    final good =
        jsonDecode(utf8.decode(await backup.createBackup()))
            as Map<String, dynamic>;
    Map<String, dynamic> copy() =>
        jsonDecode(jsonEncode(good)) as Map<String, dynamic>;

    final newerFormat = copy()..['formatVersion'] = 99;
    await bad(jsonEncode(newerFormat));
    final newerSchema = copy()..['schemaVersion'] = 999;
    await bad(jsonEncode(newerSchema));
    final unknownTable = copy();
    (unknownTable['tables'] as Map)['evil'] = [];
    await bad(jsonEncode(unknownTable));
    final missing = copy();
    (missing['tables'] as Map).remove('accounts');
    await bad(jsonEncode(missing));
    final noDate = copy()..['createdAt'] = 'yesterday-ish';
    await bad(jsonEncode(noDate));
  });

  test('unknown columns are rejected before anything is touched', () async {
    await seed();
    final doc =
        jsonDecode(utf8.decode(await backup.createBackup()))
            as Map<String, dynamic>;
    ((doc['tables'] as Map)['accounts'] as List).first['evil_column'] = 1;
    final preview = await backup.inspect(
      Uint8List.fromList(utf8.encode(jsonEncode(doc))),
    );
    final before = await counts();
    await expectLater(backup.restore(preview), throwsA(isA<BackupException>()));
    expectOnlyAuditGrew(await counts(), before);
  });

  test(
    'a failing restore rolls everything back and leaves existing data intact',
    () async {
      await seed();
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      // Break referential integrity: a transaction pointing at a missing account.
      ((doc['tables'] as Map)['transactions'] as List).first['account_id'] =
          'missing';
      final preview = await backup.inspect(
        Uint8List.fromList(utf8.encode(jsonEncode(doc))),
      );

      // Different live data than the backup.
      await backup.clearFinancialData();
      await accounts.create(
        name: 'Live',
        type: 'cash',
        currency: Currency.lkr,
        openingBalanceMinor: 5,
      );
      final before = await counts();
      await expectLater(
        backup.restore(preview),
        throwsA(isA<BackupException>()),
      );
      expectOnlyAuditGrew(await counts(), before);
      expect((await db.select(db.accounts).get()).single.name, 'Live');
    },
  );

  test(
    'receipts removed by a failed restore are cleaned up; unused ones go after success',
    () async {
      await seed(withReceipt: true);
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      (doc['receipts'] as Map)['restored.jpg'] = base64Encode([9, 9]);
      ((doc['tables'] as Map)['transactions'] as List).first['account_id'] =
          'missing';
      final preview = await backup.inspect(
        Uint8List.fromList(utf8.encode(jsonEncode(doc))),
      );
      await expectLater(
        backup.restore(preview),
        throwsA(isA<BackupException>()),
      );
      expect(await receipts.list(), isNot(contains('restored.jpg')));

      // After a clean restore, receipts the data does not use are deleted.
      await receipts.save(Uint8List.fromList([7]));
      final clean = await backup.inspect(await backup.createBackup());
      await backup.restore(clean);
      final names = await receipts.list();
      final used = (await db.select(db.transactions).get())
          .map((t) => t.receiptFile)
          .whereType<String>()
          .toSet();
      expect(names.toSet(), used);
    },
  );

  test(
    'clearFinancialData keeps profile and settings, reseeds categories',
    () async {
      await seed(withReceipt: true);
      final now = DateTime.now();
      await db
          .into(db.profiles)
          .insert(
            ProfilesCompanion.insert(
              id: 'p',
              name: 'Dee',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await backup.clearFinancialData();
      expect(await db.select(db.accounts).get(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await receipts.list(), isEmpty);
      expect((await db.select(db.profiles).get()).single.name, 'Dee');
      expect((await db.select(db.categories).get()).isNotEmpty, isTrue);
    },
  );

  test(
    'a backup made before the merchant directory restores with merchants rebuilt',
    () async {
      await seed();
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      (doc['tables'] as Map).remove('merchants');
      doc['schemaVersion'] = 6;
      final old = Uint8List.fromList(utf8.encode(jsonEncode(doc)));

      await backup.clearFinancialData();
      final preview = await backup.inspect(old);
      await backup.restore(preview);
      final m = await db.select(db.merchants).get();
      expect(m.map((x) => x.name), ['Keells']);
      expect(
        (await db.select(db.transactions).get()).single.merchant,
        'Keells',
      );
    },
  );

  test(
    'a backup whose tags predate colour and archive restores with defaults',
    () async {
      await seed();
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      for (final row in (doc['tables'] as Map)['tags'] as List) {
        (row as Map)
          ..remove('color_value')
          ..remove('is_archived');
      }
      doc['schemaVersion'] = 7;
      final old = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
      await backup.clearFinancialData();
      await backup.restore(await backup.inspect(old));
      final t = (await db.select(db.tags).get()).single;
      expect(t.name, 'food');
      expect(t.isArchived, isFalse);
      expect(t.colorValue, isNull);
      final tx = (await db.select(db.transactions).get()).single;
      expect((await txs.getDetail(tx.id)).tagNames, ['food']);
    },
  );

  test('tag colour and archive state survive backup and restore', () async {
    await seed();
    final id = (await db.select(db.tags).get()).single.id;
    await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
      const TagsCompanion(
        colorValue: Value(0xFF3B82F6),
        isArchived: Value(true),
      ),
    );
    final bytes = await backup.createBackup();
    await backup.clearFinancialData();
    await backup.restore(await backup.inspect(bytes));
    final t = (await db.select(db.tags).get()).single;
    expect(t.colorValue, 0xFF3B82F6);
    expect(t.isArchived, isTrue);
  });

  test(
    'encrypted backups use the stronger default cost, and older costs still open',
    () async {
      await seed();
      final modern = BackupService(db, receipts, prefs);
      expect(BackupService.defaultKdfIterations, greaterThanOrEqualTo(300000));
      final fresh = await modern.createBackup(password: 'correct horse');
      final env = jsonDecode(utf8.decode(fresh)) as Map;
      expect(env['iterations'], BackupService.defaultKdfIterations);
      expect(
        (await modern.inspect(fresh, password: 'correct horse')).totalRows,
        greaterThan(0),
      );
      await expectLater(
        modern.inspect(fresh, password: 'wrong'),
        throwsA(isA<BackupException>()),
      );

      // A file written by the previous version (120,000 iterations).
      final legacy = BackupService(db, receipts, prefs, kdfIterations: 120000);
      final old = await legacy.createBackup(password: 'correct horse');
      expect(
        (await modern.inspect(old, password: 'correct horse')).totalRows,
        greaterThan(0),
      );
    },
  );

  test('receipt store refuses path tricks', () async {
    expect(() => receipts.read('../secret'), throwsArgumentError);
    expect(() => receipts.delete('a/b.jpg'), throwsArgumentError);
    expect(() => receipts.saveAs('..\\x', Uint8List(1)), throwsArgumentError);
  });
}
