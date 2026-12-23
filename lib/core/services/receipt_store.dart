import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database_connection.dart';
import '../utils/ids.dart';
import 'receipt_cipher.dart';

/// Where receipt images live. Transactions reference receipts by file name
/// only, so data stays valid when the app folder moves (backup/restore,
/// reinstall).
abstract class ReceiptStore {
  /// Stores [bytes] and returns the new file name.
  Future<String> save(Uint8List bytes, {String extension = 'jpg'});
  Future<Uint8List?> read(String name);
  Future<void> delete(String name);
  Future<List<String>> list();
}

/// Receipts as files in a folder. With a [cipher] every file is encrypted at
/// rest; without one (tests, or when the database itself could not be
/// encrypted) files are stored as they are. Legacy plaintext files are still
/// readable and are encrypted by [encryptLegacy].
class DirectoryReceiptStore implements ReceiptStore {
  DirectoryReceiptStore(this.dir, {this.cipher});
  final Directory dir;
  final ReceiptCipher? cipher;

  static final _safe = RegExp(r'^[A-Za-z0-9._-]+$');

  File _file(String name) {
    // Names come from the database or a backup file: never allow a path.
    if (!_safe.hasMatch(name) || name.contains('..')) {
      throw ArgumentError('Invalid receipt file name');
    }
    return File(p.join(dir.path, name));
  }

  Future<Uint8List> _seal(Uint8List bytes) async =>
      cipher == null ? bytes : cipher!.encrypt(bytes);

  /// Writes through a temporary file so a crash never leaves a half-written
  /// receipt under its real name.
  Future<void> _write(File f, Uint8List data) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<String> save(Uint8List bytes, {String extension = 'jpg'}) async {
    await dir.create(recursive: true);
    final ext = extension.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    final name = '${newId()}.${ext.isEmpty ? 'jpg' : ext}';
    await _write(_file(name), await _seal(bytes));
    return name;
  }

  /// Writes a file under a given [name] (used by restore).
  Future<void> saveAs(String name, Uint8List bytes) async {
    await dir.create(recursive: true);
    await _write(_file(name), await _seal(bytes));
  }

  /// The image bytes, or null if the file is missing. Throws if an encrypted
  /// file is damaged or the key does not match.
  @override
  Future<Uint8List?> read(String name) async {
    final f = _file(name);
    if (!await f.exists()) return null;
    final data = await f.readAsBytes();
    if (cipher != null && ReceiptCipher.isEncrypted(data)) {
      return cipher!.decrypt(data);
    }
    return data; // legacy plaintext
  }

  /// Encrypts receipts written before encryption existed. Safe to repeat and
  /// to interrupt; returns how many files were converted.
  Future<int> encryptLegacy() async {
    final c = cipher;
    if (c == null || !await dir.exists()) return 0;
    var n = 0;
    await for (final e in dir.list()) {
      if (e is! File || e.path.endsWith('.tmp')) continue;
      final data = await e.readAsBytes();
      if (data.isEmpty || ReceiptCipher.isEncrypted(data)) continue;
      await _write(e, await c.encrypt(data));
      n++;
    }
    return n;
  }

  @override
  Future<void> delete(String name) async {
    final f = _file(name);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> list() async {
    if (!await dir.exists()) return const [];
    return [
      await for (final e in dir.list())
        if (e is File && !e.path.endsWith('.tmp')) p.basename(e.path),
    ];
  }
}

final receiptStoreProvider = FutureProvider<ReceiptStore>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  // Same protection as the database: if it is encrypted, so are the receipts.
  final plan = await DatabaseSession.ensureReady();
  final key = plan.keyHex;
  return DirectoryReceiptStore(
    Directory(p.join(docs.path, 'receipts')),
    cipher: key == null ? null : await ReceiptCipher.fromDatabaseKey(key),
  );
});
