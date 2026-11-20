import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Lets the user choose where to save [bytes]. Returns false if cancelled.
///
/// Mobile and web write the bytes themselves. On desktop the dialog only
/// returns a path, so the file is written here.
Future<bool> saveBytesAs({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
  String? dialogTitle,
}) async {
  final uri = await FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
  );
  if (uri == null) return false;
  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    if (uri.scheme == 'file') {
      await File(uri.toFilePath()).writeAsBytes(bytes, flush: true);
    }
  }
  return true;
}

/// Lets the user pick one file and returns its name and contents, or null.
Future<({String name, Uint8List bytes})?> pickFileBytes({
  String? dialogTitle,
  List<String>? extensions,
}) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: dialogTitle,
    type: extensions == null ? FileType.any : FileType.custom,
    allowedExtensions: extensions,
  );
  if (files.isEmpty) return null;
  final f = files.first;
  return (name: f.name, bytes: await f.readAsBytes());
}
