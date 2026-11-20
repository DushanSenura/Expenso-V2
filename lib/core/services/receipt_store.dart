import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/ids.dart';

/// Where receipt images live. Transactions reference receipts by file name
/// only, so data stays valid when the app folder moves (backup/restore,
/// reinstall).
abstract class ReceiptStore {
  /// Stores [bytes] and returns the new file name.
  Future<String> save(Uint8List bytes, {String extension = 'jpg'});
  Future<Uint8List?> read(String name);
  Future<void> delete(String name);
  Future<List<String>> list();

  /// Absolute path for showing the image, or null if it no longer exists.
  Future<String?> pathOf(String name);
}

class DirectoryReceiptStore implements ReceiptStore {
  DirectoryReceiptStore(this.dir);
  final Directory dir;

  static final _safe = RegExp(r'^[A-Za-z0-9._-]+$');

  File _file(String name) {
    // Names come from the database or a backup file: never allow a path.
    if (!_safe.hasMatch(name) || name.contains('..')) {
      throw ArgumentError('Invalid receipt file name');
    }
    return File(p.join(dir.path, name));
  }

  @override
  Future<String> save(Uint8List bytes, {String extension = 'jpg'}) async {
    await dir.create(recursive: true);
    final ext = extension.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    final name = '${newId()}.${ext.isEmpty ? 'jpg' : ext}';
    await _file(name).writeAsBytes(bytes, flush: true);
    return name;
  }

  /// Writes a file under a given [name] (used by restore).
  Future<void> saveAs(String name, Uint8List bytes) async {
    await dir.create(recursive: true);
    await _file(name).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> read(String name) async {
    final f = _file(name);
    return await f.exists() ? f.readAsBytes() : null;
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
        if (e is File) p.basename(e.path),
    ];
  }

  @override
  Future<String?> pathOf(String name) async {
    final f = _file(name);
    return await f.exists() ? f.path : null;
  }
}

final receiptStoreProvider = FutureProvider<ReceiptStore>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return DirectoryReceiptStore(Directory(p.join(docs.path, 'receipts')));
});
