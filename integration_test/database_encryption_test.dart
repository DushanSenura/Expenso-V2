import 'dart:io';

import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_connection.dart';
import 'package:expenso_v2/core/database/database_encryption.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Runs on a device or emulator: proves the Android native build really
/// contains the encryption engine and that a plaintext database migrates.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('encrypts a plaintext database on the device', (tester) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/enc_probe.sqlite');
    for (final s in ['', '-wal', '-shm', '.pre-encryption.bak']) {
      final f = File('${file.path}$s');
      if (f.existsSync()) f.deleteSync();
    }
    final store = MemorySecretStore();

    DatabaseSession.fileOverride = () async => file;
    DatabaseSession.storeOverride = store;
    DatabaseSession.reset();

    // A plaintext database as an older install would have.
    final plain = sqlite3.open(file.path);
    plain.execute('CREATE TABLE t (v TEXT)');
    plain.execute("INSERT INTO t VALUES ('Fictional Cafe')");
    plain.close();

    expect(
      sqlite3
          .openInMemory()
          .select('SELECT sqlite3mc_version() AS v')
          .first['v'],
      contains('SQLite3 Multiple Ciphers'),
    );

    final plan = await DatabaseEncryption(file: file, store: store).prepare();
    expect(plan.encrypted, isTrue);
    final head = file.openSync().readSync(15);
    expect(String.fromCharCodes(head), isNot('SQLite format 3'));

    final db = sqlite3.open(file.path);
    DatabaseEncryption.unlock(db, plan.keyHex!);
    expect(db.select('SELECT v FROM t').first['v'], 'Fictional Cafe');
    db.close();

    // And the app database creates and reopens an encrypted file.
    final appFile = File('${dir.path}/enc_probe_app.sqlite');
    for (final x in ['', '-wal', '-shm']) {
      final f = File('${appFile.path}$x');
      if (f.existsSync()) f.deleteSync();
    }
    DatabaseSession.fileOverride = () async => appFile;
    DatabaseSession.reset();
    final app = AppDatabase();
    final n = (await app.select(app.categories).get()).length;
    expect(n, greaterThan(0));
    await app.close();
    final appHead = appFile.openSync().readSync(15);
    expect(String.fromCharCodes(appHead), isNot('SQLite format 3'));

    DatabaseSession.reset();
    final again = AppDatabase();
    expect((await again.select(again.categories).get()).length, n);
    await again.close();

    DatabaseSession.fileOverride = null;
    DatabaseSession.storeOverride = null;
    DatabaseSession.reset();
  });
}
