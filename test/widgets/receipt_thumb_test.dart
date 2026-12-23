import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:expenso_v2/core/services/receipt_cipher.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/transactions/presentation/receipt_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A valid 1x1 PNG.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
  );

  testWidgets(
    'shows an encrypted receipt and a broken-image icon when missing',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('expenso_thumb_');
      addTearDown(() => dir.deleteSync(recursive: true));
      late DirectoryReceiptStore store;
      late String name;
      await tester.runAsync(() async {
        store = DirectoryReceiptStore(
          Directory('${dir.path}/r'),
          cipher: await ReceiptCipher.fromDatabaseKey('33' * 32),
        );
        name = await store.save(Uint8List.fromList(png), extension: 'png');
      });
      expect(
        ReceiptCipher.isEncrypted(
          File('${dir.path}/r/$name').readAsBytesSync(),
        ),
        isTrue,
      );

      Future<void> show(String file) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [receiptStoreProvider.overrideWith((ref) => store)],
            child: MaterialApp(
              home: Scaffold(body: ReceiptThumb(fileName: file)),
            ),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)),
          );
          await tester.pump();
        }
      }

      await show(name);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);

      await show('missing.png');
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
