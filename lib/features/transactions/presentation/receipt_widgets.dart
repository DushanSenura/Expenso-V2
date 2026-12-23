import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../../../app/theme/app_tokens.dart';
import '../../../core/services/receipt_store.dart';

/// Receipts need local files, which the web build does not have.
bool get receiptsSupported => !kIsWeb;

bool get _hasCamera =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Asks where the image comes from, copies it into the receipts folder and
/// returns the new file name, or null if cancelled or unavailable.
Future<String?> pickAndStoreReceipt(
  BuildContext context,
  ReceiptStore store,
) async {
  ImageSource? source = ImageSource.gallery;
  if (_hasCamera) {
    source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(c, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(c, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }
  if (source == null) return null;
  try {
    final img = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1800,
      imageQuality: 82,
    );
    if (img == null) return null;
    final bytes = await img.readAsBytes();
    var ext = p.extension(img.path).replaceFirst('.', '');
    if (ext.isEmpty) ext = 'jpg';
    final name = await store.save(bytes, extension: ext);
    // On phones the picker hands over a plaintext copy in the app's cache;
    // remove it now that an encrypted copy exists. (On desktop the path is the
    // user's own file and is left alone.)
    if (_hasCamera) {
      try {
        await File(img.path).delete();
      } catch (_) {}
    }
    return name;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not get that image. Check the app has permission for the camera or photos.',
          ),
        ),
      );
    }
    return null;
  }
}

/// Small preview of a stored receipt; tap to view full size.
class ReceiptThumb extends ConsumerWidget {
  const ReceiptThumb({super.key, required this.fileName, this.size = 72});
  final String fileName;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(receiptStoreProvider);
    return store.when(
      loading: () => SizedBox(width: size, height: size),
      error: (_, _) => _missing(),
      data: (s) => FutureBuilder<Uint8List?>(
        future: s.read(fileName).catchError((_) => null),
        builder: (context, snap) {
          final bytes = snap.data;
          if (snap.connectionState != ConnectionState.done) {
            return SizedBox(width: size, height: size);
          }
          if (bytes == null) return _missing();
          return Semantics(
            button: true,
            label: 'View receipt',
            child: GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => Dialog(
                  insetPadding: const EdgeInsets.all(AppSpacing.lg),
                  child: Stack(
                    children: [
                      InteractiveViewer(
                        child: Image.memory(bytes, fit: BoxFit.contain),
                      ),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IconButton.filledTonal(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(c),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.sm),
                child: Image.memory(
                  bytes,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _missing(),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _missing() => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(AppRadii.sm),
      color: Colors.black12,
    ),
    child: const Icon(Icons.broken_image_outlined),
  );
}
