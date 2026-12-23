import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:expenso_v2/core/services/receipt_cipher.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/transactions/presentation/receipt_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

/// Runs on a device or emulator: receipts are encrypted on the app's real
/// storage, legacy plaintext ones are converted, and the image still shows.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // A valid 1x1 PNG (fictional content).
  final png = Uint8List.fromList(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
    ),
  );

  testWidgets('receipts are encrypted on device and still display', (
    tester,
  ) async {
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/receipt_probe');
    if (dir.existsSync()) dir.deleteSync(recursive: true);

    // An older install: a plaintext receipt already on disk.
    final legacy = DirectoryReceiptStore(dir);
    final oldName = await legacy.save(png, extension: 'png');
    expect(File('${dir.path}/$oldName').readAsBytesSync(), png);

    final store = DirectoryReceiptStore(
      dir,
      cipher: await ReceiptCipher.fromDatabaseKey('5a' * 32),
    );
    // Legacy file is readable before conversion, then converted once.
    expect(await store.read(oldName), png);
    expect(await store.encryptLegacy(), 1);
    expect(await store.encryptLegacy(), 0);
    final oldOnDisk = File('${dir.path}/$oldName').readAsBytesSync();
    expect(ReceiptCipher.isEncrypted(oldOnDisk), isTrue);
    expect(oldOnDisk.sublist(1, 4), isNot(png.sublist(1, 4))); // "PNG"

    // A new receipt is encrypted from the start.
    final newName = await store.save(png, extension: 'png');
    final newOnDisk = File('${dir.path}/$newName').readAsBytesSync();
    expect(ReceiptCipher.isEncrypted(newOnDisk), isTrue);
    expect(await store.read(newName), png);

    // A different key cannot read it.
    final other = DirectoryReceiptStore(
      dir,
      cipher: await ReceiptCipher.fromDatabaseKey('6b' * 32),
    );
    await expectLater(other.read(newName), throwsA(anything));

    // The real widget shows the decrypted image.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [receiptStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          home: Scaffold(body: ReceiptThumb(fileName: newName)),
        ),
      ),
    );
    for (var i = 0; i < 20 && find.byType(Image).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);

    await tester.pumpWidget(const SizedBox());
    dir.deleteSync(recursive: true);
  });
}
