import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_connection.dart';
import 'package:expenso_v2/core/database/database_encryption.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const _plainHeader = 'SQLite format 3';

void main() {
  late Directory dir;
  late File file;
  late MemorySecretStore store;
  late DatabaseEncryption enc;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('expenso_enc_');
    file = File('${dir.path}/expenso_v2.sqlite');
    store = MemorySecretStore();
    enc = DatabaseEncryption(file: file, store: store);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String head(File f) {
    final raf = f.openSync();
    try {
      return String.fromCharCodes(raf.readSync(15));
    } finally {
      raf.closeSync();
    }
  }

  /// A populated plaintext database with fictional rows, written in WAL mode
  /// like a real install.
  void seedPlaintext({int rows = 25}) {
    final db = sqlite3.open(file.path);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT)');
    db.execute(
      'CREATE TABLE txs (id INTEGER PRIMARY KEY, account_id TEXT '
      'REFERENCES accounts(id), amount INTEGER)',
    );
    db.execute("INSERT INTO accounts VALUES ('a1', 'Everyday')");
    for (var i = 0; i < rows; i++) {
      db.execute('INSERT INTO txs (account_id, amount) VALUES (?, ?)', [
        'a1',
        i * 100,
      ]);
    }
    db.close();
  }

  int count(String path, String hex, String table) {
    final db = sqlite3.open(path);
    try {
      DatabaseEncryption.unlock(db, hex);
      return db.select('SELECT count(*) AS c FROM $table').first['c'] as int;
    } finally {
      db.close();
    }
  }

  test('the encryption engine is present (not a stock SQLite)', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    expect(
      db.select('SELECT sqlite3mc_version() AS v').first['v'],
      contains('SQLite3 Multiple Ciphers'),
    );
  });

  group('new install', () {
    test('creates a random 256-bit key and an encrypted file', () async {
      final plan = await enc.prepare();
      expect(plan.encrypted, isTrue);
      expect(plan.keyHex, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(await store.read(DatabaseEncryption.keyName), plan.keyHex);

      // Open it through the same path the app uses and write a row.
      final db = sqlite3.open(file.path);
      DatabaseEncryption.unlock(db, plan.keyHex!);
      db.execute('CREATE TABLE t (v TEXT)');
      db.execute("INSERT INTO t VALUES ('Fictional Cafe')");
      db.close();
      expect(head(file), isNot(_plainHeader));
      expect(file.readAsBytesSync().length, greaterThan(0));
      final raw = String.fromCharCodes(file.readAsBytesSync());
      expect(raw.contains('Fictional Cafe'), isFalse);
    });

    test('two installs never share a key', () async {
      final a = (await enc.prepare()).keyHex;
      final other = DatabaseEncryption(
        file: File('${dir.path}/b.sqlite'),
        store: MemorySecretStore(),
      );
      expect((await other.prepare()).keyHex, isNot(a));
    });

    test('a zero-byte leftover file is treated as new', () async {
      file.writeAsBytesSync(Uint8List(0));
      expect((await enc.prepare()).encrypted, isTrue);
    });
  });

  group('migration of a plaintext database', () {
    test('keeps every row, hides the data, and removes sidecars', () async {
      seedPlaintext();
      expect(head(file), _plainHeader);
      final plan = await enc.prepare();
      expect(plan.encrypted, isTrue);
      expect(head(file), isNot(_plainHeader));
      expect(count(file.path, plan.keyHex!, 'txs'), 25);
      expect(count(file.path, plan.keyHex!, 'accounts'), 1);
      expect(File('${file.path}-wal').existsSync(), isFalse);
      expect(
        String.fromCharCodes(file.readAsBytesSync()).contains('Everyday'),
        isFalse,
      );
      // Reading without the key fails.
      final db = sqlite3.open(file.path);
      expect(
        () => db.select('SELECT count(*) FROM txs'),
        throwsA(isA<SqliteException>()),
      );
      db.close();
    });

    test('the safety copy exists until the next successful start', () async {
      seedPlaintext();
      await enc.prepare();
      final bak = File('${file.path}.pre-encryption.bak');
      expect(bak.existsSync(), isTrue);
      expect(head(bak), _plainHeader);
      await enc.prepare(); // next start
      expect(bak.existsSync(), isFalse);
      expect(File('${file.path}.enc.tmp').existsSync(), isFalse);
    });

    test('is idempotent: a second start changes nothing', () async {
      seedPlaintext();
      final a = (await enc.prepare()).keyHex;
      final b = (await enc.prepare()).keyHex;
      expect(b, a);
      expect(count(file.path, b!, 'txs'), 25);
    });

    test(
      'a failed verification leaves the original in use, untouched',
      () async {
        seedPlaintext();
        final before = file.readAsBytesSync();
        enc.beforeSwap = () async => throw StateError('simulated failure');
        final plan = await enc.prepare();
        expect(plan.encrypted, isFalse);
        expect(plan.warning, isNotNull);
        expect(plan.warning, isNot(contains(RegExp(r'[0-9a-f]{64}'))));
        expect(file.readAsBytesSync(), before);
        expect(File('${file.path}.enc.tmp').existsSync(), isFalse);

        // The next start retries and succeeds.
        enc.beforeSwap = null;
        final retry = await enc.prepare();
        expect(retry.encrypted, isTrue);
        expect(count(file.path, retry.keyHex!, 'txs'), 25);
      },
    );

    test('crash after the key was stored but before the swap', () async {
      seedPlaintext();
      enc.beforeSwap = () async => throw StateError('crash');
      await enc.prepare(); // key stored, file still plaintext
      expect(await store.read(DatabaseEncryption.keyName), isNotNull);
      enc.beforeSwap = null;
      final plan = await enc.prepare();
      expect(plan.keyHex, await store.read(DatabaseEncryption.keyName));
      expect(count(file.path, plan.keyHex!, 'txs'), 25);
    });

    test('crash between moving the original aside and the swap', () async {
      seedPlaintext();
      final plan = await enc.prepare();
      // Simulate: original moved to .bak, encrypted copy still named .tmp.
      final bak = File('${file.path}.pre-encryption.bak');
      final tmp = File('${file.path}.enc.tmp');
      file.renameSync(tmp.path);
      expect(file.existsSync(), isFalse);
      final again = await enc.prepare();
      expect(again.keyHex, plan.keyHex);
      expect(count(file.path, plan.keyHex!, 'txs'), 25);
      expect(bak.existsSync(), isFalse); // cleaned once the open succeeded
    });

    test(
      'crash that left only the safety copy restores it, then migrates',
      () async {
        seedPlaintext();
        await enc.prepare();
        final bak = File('${file.path}.pre-encryption.bak');
        file.deleteSync(); // encrypted file lost; only .bak remains
        await store.write(DatabaseEncryption.keyName, 'ab' * 32);
        final plan = await enc.prepare();
        expect(plan.encrypted, isTrue);
        expect(count(file.path, plan.keyHex!, 'txs'), 25);
        expect(
          bak.existsSync(),
          isTrue,
        ); // new safety copy of the restored file
      },
    );

    test('a stale temp file from an earlier crash is ignored', () async {
      seedPlaintext();
      File('${file.path}.enc.tmp').writeAsBytesSync([1, 2, 3, 4]);
      final plan = await enc.prepare();
      expect(count(file.path, plan.keyHex!, 'txs'), 25);
    });
  });

  group('key loss and wrong key', () {
    test(
      'encrypted file with no key reports key loss, not data loss',
      () async {
        seedPlaintext();
        await enc.prepare();
        final bytes = file.readAsBytesSync();
        await store.delete(DatabaseEncryption.keyName);
        await expectLater(
          enc.prepare(),
          throwsA(isA<DatabaseKeyLostException>()),
        );
        expect(file.readAsBytesSync(), bytes); // untouched
      },
    );

    test('a different key is rejected, and the file is untouched', () async {
      seedPlaintext();
      await enc.prepare();
      final bytes = file.readAsBytesSync();
      await store.write(DatabaseEncryption.keyName, 'cd' * 32);
      await expectLater(
        enc.prepare(),
        throwsA(isA<DatabaseKeyLostException>()),
      );
      expect(file.readAsBytesSync(), bytes);
    });

    test(
      'start fresh removes the data and the key, then a new DB works',
      () async {
        seedPlaintext();
        await enc.prepare();
        await store.delete(DatabaseEncryption.keyName);
        await enc.startFresh();
        expect(file.existsSync(), isFalse);
        final plan = await enc.prepare();
        expect(plan.encrypted, isTrue);
      },
    );
  });

  test('the app database works end to end on an encrypted file', () async {
    DatabaseSession.fileOverride = () async => file;
    DatabaseSession.storeOverride = store;
    DatabaseSession.reset();
    addTearDown(() {
      DatabaseSession.fileOverride = null;
      DatabaseSession.storeOverride = null;
      DatabaseSession.reset();
    });

    var db = AppDatabase();
    // Default categories are seeded on first open.
    final seeded = await db.select(db.categories).get();
    expect(seeded, isNotEmpty);
    await db.close();
    expect(head(file), isNot(_plainHeader));

    // Reopen (a new process would call ensureReady again).
    DatabaseSession.reset();
    db = AppDatabase();
    expect((await db.select(db.categories).get()).length, seeded.length);
    await db.close();

    // The file cannot be read without the key.
    final raw = sqlite3.open(file.path);
    expect(
      () => raw.select('SELECT count(*) FROM categories'),
      throwsA(isA<SqliteException>()),
    );
    raw.close();
  });

  test('a plaintext app database is migrated on first open', () async {
    // Build a real v10 plaintext database through Drift.
    final plain = AppDatabase.forTesting(NativeDatabase(file));
    final n = (await plain.select(plain.categories).get()).length;
    await plain.close();
    expect(head(file), _plainHeader);

    DatabaseSession.fileOverride = () async => file;
    DatabaseSession.storeOverride = store;
    DatabaseSession.reset();
    addTearDown(() {
      DatabaseSession.fileOverride = null;
      DatabaseSession.storeOverride = null;
      DatabaseSession.reset();
    });
    final db = AppDatabase();
    expect((await db.select(db.categories).get()).length, n);
    await db.close();
    expect(head(file), isNot(_plainHeader));
  });
}
