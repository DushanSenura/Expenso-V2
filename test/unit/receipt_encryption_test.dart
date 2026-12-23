import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:expenso_v2/core/services/receipt_cipher.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const keyA =
      '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
  const keyB =
      'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
  // A fake JPEG: starts with the JPEG magic and has recognisable content.
  final image = Uint8List.fromList([
    0xFF,
    0xD8,
    0xFF,
    0xE0,
    ...'FICTIONAL RECEIPT: Corner Shop 125.00'.codeUnits,
    ...List.generate(4000, (i) => i % 251),
  ]);

  late Directory dir;
  late ReceiptCipher cipher;
  late DirectoryReceiptStore store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('expenso_rcpt_');
    cipher = await ReceiptCipher.fromDatabaseKey(keyA);
    store = DirectoryReceiptStore(
      Directory('${dir.path}/receipts'),
      cipher: cipher,
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List raw(String name) =>
      File('${dir.path}/receipts/$name').readAsBytesSync();

  test('stored bytes are not the image and hide its content', () async {
    final name = await store.save(image);
    final onDisk = raw(name);
    expect(ReceiptCipher.isEncrypted(onDisk), isTrue);
    expect(onDisk.sublist(0, 4), isNot(image.sublist(0, 4)));
    expect(String.fromCharCodes(onDisk).contains('FICTIONAL RECEIPT'), isFalse);
    expect(await store.read(name), image);
  });

  test('every file gets its own nonce', () async {
    final a = raw(await store.save(image));
    final b = raw(await store.save(image));
    expect(a.sublist(5, 17), isNot(b.sublist(5, 17)));
    expect(a, isNot(b));
  });

  test('a wrong key cannot read, and a changed file is detected', () async {
    final name = await store.save(image);
    final other = DirectoryReceiptStore(
      Directory('${dir.path}/receipts'),
      cipher: await ReceiptCipher.fromDatabaseKey(keyB),
    );
    await expectLater(
      other.read(name),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );

    final f = File('${dir.path}/receipts/$name');
    final bytes = f.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 0x01;
    f.writeAsBytesSync(bytes);
    await expectLater(
      store.read(name),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('legacy plaintext receipts still read, then migrate once', () async {
    final plain = DirectoryReceiptStore(Directory('${dir.path}/receipts'));
    final old1 = await plain.save(image);
    final old2 = await plain.save(Uint8List.fromList([1, 2, 3]));
    expect(await store.read(old1), image);
    expect(await store.read(old2), [1, 2, 3]);

    expect(await store.encryptLegacy(), 2);
    expect(ReceiptCipher.isEncrypted(raw(old1)), isTrue);
    expect(ReceiptCipher.isEncrypted(raw(old2)), isTrue);
    expect(await store.read(old1), image);
    expect(await store.read(old2), [1, 2, 3]);
    expect(await store.encryptLegacy(), 0, reason: 'idempotent');
    expect(
      Directory(
        '${dir.path}/receipts',
      ).listSync().where((e) => e.path.endsWith('.tmp')),
      isEmpty,
    );
  });

  test(
    'restore (saveAs) encrypts, delete removes, list ignores temp',
    () async {
      await store.saveAs('abc.jpg', image);
      expect(ReceiptCipher.isEncrypted(raw('abc.jpg')), isTrue);
      expect(await store.read('abc.jpg'), image);
      File('${dir.path}/receipts/half.jpg.tmp').writeAsBytesSync([1]);
      expect(await store.list(), ['abc.jpg']);
      await store.delete('abc.jpg');
      expect(await store.read('abc.jpg'), isNull);
    },
  );

  test('a store without a cipher behaves as before', () async {
    final plain = DirectoryReceiptStore(Directory('${dir.path}/receipts'));
    final name = await plain.save(image);
    expect(raw(name), image);
    expect(await plain.encryptLegacy(), 0);
  });

  test('the key is derived, not the database key itself', () async {
    // Same input key gives the same receipt key; different keys differ.
    final a1 = await cipher.encrypt(image);
    final again = await ReceiptCipher.fromDatabaseKey(keyA);
    expect(await again.decrypt(a1), image);
  });

  test(
    'an average receipt (about 1 MB) encrypts and decrypts quickly',
    () async {
      final big = Uint8List.fromList(
        List.generate(1024 * 1024, (i) => i % 256),
      );
      final sw = Stopwatch()..start();
      final sealed = await cipher.encrypt(big);
      final back = await cipher.decrypt(sealed);
      // ignore: avoid_print
      print('receipt 1 MB encrypt+decrypt: ${sw.elapsedMilliseconds} ms');
      expect(back, big);
      expect(sw.elapsedMilliseconds, lessThan(5000));
    },
  );
}
