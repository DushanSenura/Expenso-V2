import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../security/secret_store.dart';
import 'database_encryption.dart';

/// Opens the on-device, encrypted SQLite database (SQLite3 Multiple Ciphers).
///
/// The first call decides, once per run, whether the file is new, encrypted or
/// a plaintext database to migrate; see [DatabaseEncryption].
QueryExecutor openConnection() => DatabaseConnection.delayed(
  Future(() async {
    final plan = await DatabaseSession.ensureReady();
    final file = await DatabaseSession.databaseFile();
    final key = plan.keyHex;
    final executor = NativeDatabase.createInBackground(
      file,
      setup: key == null ? null : (db) => DatabaseEncryption.unlock(db, key),
    );
    return DatabaseConnection(executor);
  }),
);

/// Process-wide state for opening the database.
class DatabaseSession {
  static const _name = 'expenso_v2';
  static Future<DatabasePlan>? _plan;
  static bool _configured = false;

  /// Test hook: replace where the file lives and where the key is kept.
  static Future<File> Function()? fileOverride;
  static SecretStore? storeOverride;

  static Future<File> databaseFile() async {
    final o = fileOverride;
    if (o != null) return o();
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, '$_name.sqlite'));
  }

  static DatabaseEncryption _encryption(File f) => DatabaseEncryption(
    file: f,
    store: storeOverride ?? const PlatformSecretStore(),
  );

  /// Migrates or creates the encrypted database. Cached for the process.
  /// Throws [DatabaseKeyLostException] if the data cannot be read.
  static Future<DatabasePlan> ensureReady() {
    return _plan ??= () async {
      final file = await databaseFile();
      if (!_configured && fileOverride == null) {
        // The system temp folder is inaccessible on Android.
        final cache = await getTemporaryDirectory();
        sqlite3.tempDirectory = cache.path;
        _configured = true;
      }
      return _encryption(file).prepare();
    }();
  }

  /// Forgets the cached decision, so the next open decides again.
  static void reset() => _plan = null;

  /// Deletes the unreadable database and its key, then forgets the cache.
  static Future<void> startFresh() async {
    await _encryption(await databaseFile()).startFresh();
    reset();
  }
}
