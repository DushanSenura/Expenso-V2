import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/services/receipt_store.dart';

Future<SecretKey> _derive((String, List<int>, int) a) => Pbkdf2(
  macAlgorithm: Hmac.sha256(),
  iterations: a.$3,
  bits: 256,
).deriveKeyFromPassword(password: a.$1, nonce: a.$2);

Future<List<int>> _deriveBytes((String, List<int>, int) a) async =>
    (await (await _derive(a)).extractBytes());

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a backup file contains, shown to the user before anything changes.
class BackupPreview {
  const BackupPreview({
    required this.createdAt,
    required this.formatVersion,
    required this.schemaVersion,
    required this.tableCounts,
    required this.receiptCount,
    required this.wasEncrypted,
    required this.document,
  });
  final DateTime createdAt;
  final int formatVersion;
  final int schemaVersion;
  final Map<String, int> tableCounts;
  final int receiptCount;
  final bool wasEncrypted;
  final Map<String, Object?> document;

  int get totalRows => tableCounts.values.fold(0, (a, b) => a + b);
}

class RestoreResult {
  const RestoreResult(this.rows, this.receipts);
  final int rows;
  final int receipts;
}

/// Versioned local backup and restore.
///
/// File format (JSON): `{expenso:"backup", formatVersion, schemaVersion,
/// createdAt, tables:{name:[row,...]}, preferences:{...}, receipts:{name:b64}}`.
/// With a password the whole document is encrypted with AES-256-GCM using a
/// key from PBKDF2-HMAC-SHA256 and wrapped in an `encrypted-backup` envelope.
///
/// The app-lock PIN, its salt and hash, and biometric settings are never
/// included. Restore runs in one database transaction and is rolled back if
/// validation, a constraint, or the final integrity check fails.
class BackupService {
  BackupService(
    this._db,
    this._receipts,
    this._prefs, {
    this.kdfIterations = defaultKdfIterations,
  });
  final AppDatabase _db;
  final ReceiptStore _receipts;
  final SharedPreferences _prefs;
  final int kdfIterations;

  /// PBKDF2 cost for new encrypted backups (stored in each backup, so older
  /// files made with 120,000 still open). About 1.3 s on a desktop CPU.
  static const defaultKdfIterations = 310000;
  static const _isolateThreshold = 50000;

  static const formatVersion = 1;
  static const _magic = 'backup';
  static const _encMagic = 'encrypted-backup';

  static const _prefKeys = {
    'theme_mode',
    'hide_balances',
    'dashboard_layout',
    'budget_caution_pct',
    'budget_critical_pct',
    'onboarding_done',
    'profile_done',
  };
  static const _prefPrefix = 'notif_';

  bool _backedUpPref(String k) =>
      _prefKeys.contains(k) || k.startsWith(_prefPrefix);

  List<String> get _tableNames => [
    for (final t in _db.allTables) t.actualTableName,
  ];

  // ----------------------------------------------------------------- create

  Future<Uint8List> createBackup({String? password, DateTime? now}) async {
    final tables = <String, Object?>{};
    for (final name in _tableNames) {
      final rows = await _db.customSelect('SELECT * FROM "$name"').get();
      tables[name] = [for (final r in rows) _jsonRow(r.data)];
    }
    final receipts = <String, String>{};
    final referenced = <String>{};
    for (final r
        in await _db
            .customSelect(
              'SELECT receipt_file FROM transactions WHERE receipt_file IS NOT NULL',
            )
            .get()) {
      referenced.add(r.read<String>('receipt_file'));
    }
    for (final name in referenced) {
      final bytes = await _receipts.read(name);
      if (bytes != null) receipts[name] = base64Encode(bytes);
    }
    final prefs = <String, Object?>{};
    for (final k in _prefs.getKeys().where(_backedUpPref)) {
      prefs[k] = _prefs.get(k);
    }
    final doc = <String, Object?>{
      'expenso': _magic,
      'formatVersion': formatVersion,
      'schemaVersion': _db.schemaVersion,
      'createdAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'tables': tables,
      'preferences': prefs,
      'receipts': receipts,
    };
    final plain = utf8.encode(jsonEncode(doc));
    if (password == null || password.isEmpty) return Uint8List.fromList(plain);
    return Uint8List.fromList(
      utf8.encode(jsonEncode(await _encrypt(plain, password))),
    );
  }

  Map<String, Object?> _jsonRow(Map<String, Object?> data) {
    final out = <String, Object?>{};
    data.forEach((k, v) {
      if (v is Uint8List) {
        throw const BackupException('Unexpected binary column.');
      }
      out[k] = v;
    });
    return out;
  }

  Future<Map<String, Object?>> _encrypt(
    List<int> plain,
    String password,
  ) async {
    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _kdf(password, salt, kdfIterations);
    final box = await AesGcm.with256bits().encrypt(plain, secretKey: key);
    return {
      'expenso': _encMagic,
      'formatVersion': formatVersion,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': kdfIterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'cipherText': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  /// Key stretching is CPU heavy, so it runs off the UI isolate at real costs.
  Future<SecretKey> _kdf(
    String password,
    List<int> salt,
    int iterations,
  ) async {
    if (iterations < _isolateThreshold) {
      return _derive((password, salt, iterations));
    }
    final bytes = await compute(_deriveBytes, (password, salt, iterations));
    return SecretKey(bytes);
  }

  // ---------------------------------------------------------------- inspect

  /// True when [bytes] are an encrypted backup (a password is required).
  bool isEncrypted(Uint8List bytes) {
    try {
      final m = jsonDecode(utf8.decode(bytes));
      return m is Map && m['expenso'] == _encMagic;
    } catch (_) {
      return false;
    }
  }

  /// Parses and validates a backup without changing any data.
  Future<BackupPreview> inspect(Uint8List bytes, {String? password}) async {
    Object? parsed;
    try {
      parsed = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const BackupException('This file is not an Expenso backup.');
    }
    if (parsed is! Map<String, dynamic>) {
      throw const BackupException('This file is not an Expenso backup.');
    }
    var wasEncrypted = false;
    var doc = parsed;
    if (parsed['expenso'] == _encMagic) {
      wasEncrypted = true;
      if (password == null || password.isEmpty) {
        throw const BackupException(
          'This backup is encrypted. Enter its password.',
        );
      }
      doc = await _decrypt(parsed, password);
    }
    return _validate(doc, wasEncrypted);
  }

  Future<Map<String, dynamic>> _decrypt(
    Map<String, dynamic> env,
    String password,
  ) async {
    try {
      final iterations = env['iterations'] as int;
      if (iterations < 1000 || iterations > 5000000) {
        throw const BackupException('Unsupported encryption settings.');
      }
      final key = await _kdf(
        password,
        base64Decode(env['salt'] as String),
        iterations,
      );
      final box = SecretBox(
        base64Decode(env['cipherText'] as String),
        nonce: base64Decode(env['nonce'] as String),
        mac: Mac(base64Decode(env['mac'] as String)),
      );
      final plain = await AesGcm.with256bits().decrypt(box, secretKey: key);
      final doc = jsonDecode(utf8.decode(plain));
      if (doc is! Map<String, dynamic>) {
        throw const BackupException('The backup is damaged.');
      }
      return doc;
    } on SecretBoxAuthenticationError {
      throw const BackupException(
        'Wrong password, or the file has been altered.',
      );
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException(
        'The backup is damaged or uses an unsupported format.',
      );
    }
  }

  BackupPreview _validate(Map<String, dynamic> doc, bool wasEncrypted) {
    if (doc['expenso'] != _magic) {
      throw const BackupException('This file is not an Expenso backup.');
    }
    final fv = doc['formatVersion'];
    final sv = doc['schemaVersion'];
    if (fv is! int || sv is! int) {
      throw const BackupException('The backup is missing version information.');
    }
    if (fv > formatVersion) {
      throw const BackupException(
        'This backup was made by a newer version of Expenso. Update the app to restore it.',
      );
    }
    if (sv > _db.schemaVersion) {
      throw const BackupException(
        'This backup uses a newer data layout than this app understands. Update the app to restore it.',
      );
    }
    final tables = doc['tables'];
    if (tables is! Map) throw const BackupException('The backup has no data.');
    final known = _tableNames.toSet();
    final counts = <String, int>{};
    for (final entry in tables.entries) {
      final name = entry.key as String;
      if (!known.contains(name)) {
        throw BackupException('Unknown data section “$name”.');
      }
      final rows = entry.value;
      if (rows is! List) throw BackupException('Section “$name” is damaged.');
      for (final r in rows) {
        if (r is! Map) throw BackupException('Section “$name” is damaged.');
        for (final v in r.values) {
          if (v != null && v is! int && v is! String && v is! double) {
            throw BackupException(
              'Section “$name” contains unsupported values.',
            );
          }
        }
      }
      counts[name] = rows.length;
    }
    if (sv == _db.schemaVersion && known.any((t) => !tables.containsKey(t))) {
      throw const BackupException('The backup is incomplete.');
    }
    final receipts = doc['receipts'];
    if (receipts != null && receipts is! Map) {
      throw const BackupException('The receipts section is damaged.');
    }
    final created = DateTime.tryParse('${doc['createdAt']}');
    if (created == null) {
      throw const BackupException('The backup has no valid date.');
    }
    return BackupPreview(
      createdAt: created.toLocal(),
      formatVersion: fv,
      schemaVersion: sv,
      tableCounts: counts,
      receiptCount: (receipts as Map?)?.length ?? 0,
      wasEncrypted: wasEncrypted,
      document: doc,
    );
  }

  // ---------------------------------------------------------------- restore

  /// Replaces all data with the backup's. Nothing is changed unless every
  /// step succeeds: on any failure the database is rolled back untouched.
  Future<RestoreResult> restore(BackupPreview preview) async {
    try {
      final r = await _restore(preview);
      // Written after the restore, because the restore replaces the audit log.
      await _db.auditEvent(
        'backup',
        'restore',
        '${r.rows} rows, ${r.receipts} receipts; backup from '
            '${preview.createdAt.toIso8601String()}'
            '${preview.wasEncrypted ? ' (encrypted)' : ''}',
      );
      return r;
    } catch (e) {
      await _db.auditEvent(
        'backup',
        'restore_failed',
        e is BackupException ? e.message : 'unexpected error',
      );
      rethrow;
    }
  }

  /// Records that a backup file was created and saved by the user.
  Future<void> logBackupSaved({required bool encrypted}) => _db.auditEvent(
    'backup',
    'create',
    encrypted ? 'encrypted' : 'not encrypted',
  );

  Future<RestoreResult> _restore(BackupPreview preview) async {
    final doc = preview.document;
    final tables = (doc['tables'] as Map).cast<String, Object?>();
    final order = _tableNames;

    // Column names per table, to reject rows with unknown columns.
    final columns = <String, Set<String>>{};
    for (final name in order) {
      final info = await _db.customSelect('PRAGMA table_info("$name")').get();
      columns[name] = {for (final r in info) r.read<String>('name')};
    }
    for (final name in tables.keys) {
      for (final row in (tables[name] as List).cast<Map>()) {
        final extra = row.keys.where((k) => !columns[name]!.contains(k));
        if (extra.isNotEmpty) {
          throw BackupException(
            'Section “$name” has unknown field “${extra.first}”.',
          );
        }
      }
    }

    // Receipts first, so a database failure can remove exactly what was added.
    final written = <String>[];
    final incoming = ((doc['receipts'] as Map?) ?? const {})
        .cast<String, Object?>();
    final store = _receipts;
    try {
      for (final e in incoming.entries) {
        final bytes = base64Decode(e.value as String);
        // Names are random ids, so an existing file of the same name is the
        // same receipt: keep it, and only track files this restore creates.
        if (store is DirectoryReceiptStore && await store.read(e.key) == null) {
          await store.saveAs(e.key, bytes);
          written.add(e.key);
        }
      }

      await _db.transaction(() async {
        await _db.customStatement('PRAGMA defer_foreign_keys = ON');
        for (final name in order.reversed) {
          await _db.customStatement('DELETE FROM "$name"');
        }
        var inserted = 0;
        for (final name in order) {
          final rows = (tables[name] as List?)?.cast<Map>() ?? const [];
          for (final row in rows) {
            final cols = row.keys.cast<String>().toList();
            final sql =
                'INSERT INTO "$name" (${cols.map((c) => '"$c"').join(',')}) '
                'VALUES (${List.filled(cols.length, '?').join(',')})';
            await _db.customStatement(sql, [for (final c in cols) row[c]]);
            inserted++;
          }
        }
        // Verification: relational integrity and row counts.
        final fk = await _db.customSelect('PRAGMA foreign_key_check').get();
        if (fk.isNotEmpty) {
          throw const BackupException(
            'The backup is inconsistent (broken links between records).',
          );
        }
        var counted = 0;
        for (final name in order) {
          final expected = (tables[name] as List?)?.length ?? 0;
          final r = await _db
              .customSelect('SELECT COUNT(*) AS c FROM "$name"')
              .getSingle();
          final actual = r.read<int>('c');
          if (actual != expected) {
            throw BackupException(
              'Verification failed for “$name”: expected $expected rows, found $actual.',
            );
          }
          counted += actual;
        }
        if (counted != inserted) {
          throw const BackupException('Verification failed.');
        }
      });
    } on BackupException {
      await _removeAll(written);
      rethrow;
    } catch (e) {
      await _removeAll(written);
      throw BackupException(
        'Restore failed and nothing was changed. (${e.runtimeType})',
      );
    }

    // Preferences, then clean up receipts the restored data no longer uses.
    final prefs = ((doc['preferences'] as Map?) ?? const {})
        .cast<String, Object?>();
    for (final e in prefs.entries.where((e) => _backedUpPref(e.key))) {
      final v = e.value;
      if (v is bool) {
        await _prefs.setBool(e.key, v);
      } else if (v is int) {
        await _prefs.setInt(e.key, v);
      } else if (v is double) {
        await _prefs.setDouble(e.key, v);
      } else if (v is String) {
        await _prefs.setString(e.key, v);
      }
    }
    await _deleteUnreferencedReceipts();
    // Backups from before the merchant directory carry no merchant rows.
    await _db.backfillMerchants();
    // Raw SQL does not notify live queries, so tell them everything changed.
    _db.markTablesUpdated(_db.allTables);
    return RestoreResult(preview.totalRows, incoming.length);
  }

  Future<void> _removeAll(List<String> names) async {
    for (final n in names) {
      try {
        await _receipts.delete(n);
      } catch (_) {}
    }
  }

  /// Removes receipt files no transaction refers to (for example after a
  /// transaction was deleted). Run at launch, when undo is no longer possible.
  Future<void> deleteUnusedReceipts() => _deleteUnreferencedReceipts();

  Future<void> _deleteUnreferencedReceipts() async {
    final rows = await _db
        .customSelect(
          'SELECT receipt_file FROM transactions WHERE receipt_file IS NOT NULL',
        )
        .get();
    final keep = {for (final r in rows) r.read<String>('receipt_file')};
    for (final n in await _receipts.list()) {
      if (!keep.contains(n)) await _receipts.delete(n);
    }
  }

  // ------------------------------------------------------------ wipe data

  /// Deletes every financial record and receipt. The local profile, the
  /// preferences and the app lock are kept.
  Future<void> clearFinancialData() async {
    const keep = {'profiles', 'app_settings'};
    await _db.transaction(() async {
      for (final name in _tableNames.reversed.where((n) => !keep.contains(n))) {
        await _db.customStatement('DELETE FROM "$name"');
      }
    });
    await _db.seedDefaultCategories();
    // The wipe also cleared the audit log; start it again with this event.
    await _db.auditEvent('backup', 'clear_financial_data');
    _db.markTablesUpdated(_db.allTables);
    for (final n in await _receipts.list()) {
      await _receipts.delete(n);
    }
  }
}

final backupServiceProvider = FutureProvider<BackupService>((ref) async {
  final receipts = await ref.watch(receiptStoreProvider.future);
  return BackupService(
    ref.watch(appDatabaseProvider),
    receipts,
    ref.watch(sharedPreferencesProvider),
  );
});
