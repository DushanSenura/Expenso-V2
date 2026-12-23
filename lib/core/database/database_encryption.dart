import 'dart:io';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../security/secret_store.dart';

/// The database file is encrypted but its key is not available (secure storage
/// was cleared, or the key does not match). The data cannot be read.
class DatabaseKeyLostException implements Exception {
  const DatabaseKeyLostException(this.reason);
  final String reason;
  @override
  String toString() => 'DatabaseKeyLostException: $reason';
}

/// What [DatabaseEncryption.prepare] decided.
class DatabasePlan {
  const DatabasePlan.encrypted(this.keyHex) : warning = null;
  const DatabasePlan.plaintext(this.warning) : keyHex = null;

  /// 64 hex characters (a 256-bit key), or null when the database could not be
  /// encrypted and is still being used as it was.
  final String? keyHex;

  /// Why encryption is not active, shown to the user. Never contains a key.
  final String? warning;

  bool get encrypted => keyHex != null;
}

/// Encrypts the on-device database at rest and migrates existing plaintext
/// databases in place.
///
/// The key is 32 random bytes from [Random.secure]. It is kept only in the
/// platform secure store and is never derived from the PIN or hard-coded.
///
/// Migration of an existing plaintext file, in order:
///  1. the key is generated and stored (so a crash later is recoverable);
///  2. the plaintext file is checkpointed and copied to `<db>.enc.tmp`;
///  3. the copy is encrypted in place and verified (integrity check, foreign
///     key check, identical row counts for every table, header no longer
///     plaintext);
///  4. the original is renamed to `<db>.pre-encryption.bak` and the copy takes
///     its place;
///  5. the backup is wiped on the next successful start.
/// A failure before step 4 leaves the original untouched and in use.
class DatabaseEncryption {
  DatabaseEncryption({required this.file, required this.store});

  final File file;
  final SecretStore store;

  static const keyName = 'db_key_v1';
  static const _header = 'SQLite format 3\u0000';

  File get _tmp => File('${file.path}.enc.tmp');
  File get _bak => File('${file.path}.pre-encryption.bak');

  /// Test hook: runs after the encrypted copy is verified and before the swap.
  Future<void> Function()? beforeSwap;

  /// Decides how to open the database, migrating it if needed.
  /// Throws [DatabaseKeyLostException] when the data is unreadable.
  Future<DatabasePlan> prepare() async {
    await _recoverInterruptedSwap();
    final key = await store.read(keyName);
    final state = _inspect();
    switch (state) {
      case _FileState.missing:
        _removeSidecars(file);
        return DatabasePlan.encrypted(key ?? await _newKey());
      case _FileState.encrypted:
        if (key == null) {
          throw const DatabaseKeyLostException(
            'The database is encrypted but its key is not on this device.',
          );
        }
        if (!_opensWith(file, key)) {
          throw const DatabaseKeyLostException(
            'The stored key does not open the database.',
          );
        }
        await _wipe(_bak);
        await _wipe(_tmp);
        return DatabasePlan.encrypted(key);
      case _FileState.plaintext:
        final k = key ?? await _newKey();
        try {
          await _migrate(k);
        } catch (e) {
          await _wipe(_tmp);
          return const DatabasePlan.plaintext(
            'Your data could not be encrypted and is unchanged. '
            'It will be retried the next time the app starts.',
          );
        }
        return DatabasePlan.encrypted(k);
    }
  }

  /// Deletes the unreadable database and its key so the app can start fresh.
  /// Data in an encrypted backup can then be restored from the Backup screen.
  Future<void> startFresh() async {
    for (final f in [file, _tmp, _bak]) {
      await _wipe(f);
    }
    _removeSidecars(file);
    await store.delete(keyName);
  }

  // ------------------------------------------------------------------ keys

  Future<String> _newKey() async {
    final rnd = Random.secure();
    final hex = List.generate(
      32,
      (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await store.write(keyName, hex);
    return hex;
  }

  /// The SQL that applies a key to a freshly opened connection.
  static String keyPragma(String hex) => "PRAGMA key = \"x'$hex'\"";

  /// Applies [hex] to [db] and proves the encryption engine is really there
  /// (a stock SQLite would ignore the key and silently stay plaintext) and
  /// that the key opens the file. Throws otherwise.
  static void unlock(Database db, String hex) {
    requireEngine();
    db.execute(keyPragma(hex));
    db.select('SELECT count(*) FROM sqlite_master');
  }

  static bool? _engine;

  /// Throws unless the linked SQLite is SQLite3 Multiple Ciphers. A stock
  /// SQLite would ignore the key and silently stay plaintext.
  static void requireEngine() {
    if (_engine == true) return;
    final probe = sqlite3.openInMemory();
    try {
      probe.select('SELECT sqlite3mc_version()');
      _engine = true;
    } on SqliteException {
      _engine = false;
    } finally {
      probe.close();
    }
    if (_engine != true) {
      throw StateError('The encryption engine is not available.');
    }
  }

  // ------------------------------------------------------------- inspection

  _FileState _inspect() {
    if (!file.existsSync()) return _FileState.missing;
    if (file.lengthSync() == 0) {
      file.deleteSync();
      return _FileState.missing;
    }
    final raf = file.openSync();
    try {
      final head = raf.readSync(16);
      return String.fromCharCodes(head) == _header
          ? _FileState.plaintext
          : _FileState.encrypted;
    } finally {
      raf.closeSync();
    }
  }

  bool _opensWith(File f, String hex) {
    Database? db;
    try {
      db = sqlite3.open(f.path);
      unlock(db, hex);
      return true;
    } on SqliteException {
      return false;
    } finally {
      db?.close();
    }
  }

  // -------------------------------------------------------------- migration

  Future<void> _migrate(String hex) async {
    // Fold the write-ahead log into the main file and remember what is there.
    final src = sqlite3.open(file.path);
    final Map<String, int> before;
    try {
      src.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      before = _counts(src);
    } finally {
      src.close();
    }
    await _wipe(_tmp);
    _removeSidecars(_tmp);
    file.copySync(_tmp.path);

    final enc = sqlite3.open(_tmp.path);
    try {
      enc.execute('PRAGMA journal_mode = DELETE');
      enc.execute("PRAGMA rekey = \"x'$hex'\"");
    } finally {
      enc.close();
    }

    // Verify the encrypted copy before it replaces anything.
    if (_inspect2(_tmp) != _FileState.encrypted) {
      throw StateError('The copy is still plaintext.');
    }
    final check = sqlite3.open(_tmp.path);
    try {
      unlock(check, hex);
      final integrity = check.select('PRAGMA integrity_check').first.values;
      if (integrity.first != 'ok') throw StateError('Integrity check failed.');
      if (check.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw StateError('Foreign key check failed.');
      }
      final after = _counts(check);
      if (after.length != before.length ||
          before.entries.any((e) => after[e.key] != e.value)) {
        throw StateError('Row counts differ after encryption.');
      }
    } finally {
      check.close();
    }
    if (beforeSwap != null) await beforeSwap!();

    // Swap. The key is already stored, so a crash anywhere here is recovered
    // by _recoverInterruptedSwap on the next start.
    await _wipe(_bak);
    file.renameSync(_bak.path);
    _removeSidecars(file);
    _tmp.renameSync(file.path);
  }

  _FileState _inspect2(File f) {
    final raf = f.openSync();
    try {
      return String.fromCharCodes(raf.readSync(16)) == _header
          ? _FileState.plaintext
          : _FileState.encrypted;
    } finally {
      raf.closeSync();
    }
  }

  Map<String, int> _counts(Database db) {
    final tables = db
        .select(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%'",
        )
        .map((r) => r['name'] as String);
    return {
      for (final t in tables)
        t: db.select('SELECT count(*) AS c FROM "$t"').first['c'] as int,
    };
  }

  /// A crash between "original moved aside" and "copy moved into place" leaves
  /// no database file. Put back whichever complete file exists.
  Future<void> _recoverInterruptedSwap() async {
    if (file.existsSync()) return;
    final key = await store.read(keyName);
    if (key != null && _tmp.existsSync() && _opensWith(_tmp, key)) {
      _tmp.renameSync(file.path);
      return;
    }
    if (_bak.existsSync()) {
      _bak.renameSync(file.path);
    }
  }

  // ---------------------------------------------------------------- cleanup

  void _removeSidecars(File f) {
    for (final s in const ['-wal', '-shm', '-journal']) {
      final side = File('${f.path}$s');
      if (side.existsSync()) side.deleteSync();
    }
  }

  /// Overwrites with zeros, then deletes. Best effort: flash storage may keep
  /// old blocks, which is why the encrypted copy matters more than this.
  Future<void> _wipe(File f) async {
    if (!f.existsSync()) return;
    try {
      final len = f.lengthSync();
      final raf = f.openSync(mode: FileMode.write);
      try {
        final chunk = List<int>.filled(64 * 1024, 0);
        for (var w = 0; w < len; w += chunk.length) {
          raf.writeFromSync(chunk, 0, min(chunk.length, len - w));
        }
        raf.flushSync();
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      // Fall through to a plain delete.
    }
    f.deleteSync();
  }
}

enum _FileState { missing, plaintext, encrypted }
