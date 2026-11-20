import 'package:flutter/foundation.dart';

/// Disposes text controllers once a dialog's closing animation has finished.
///
/// Disposing them straight after `await showDialog(...)` breaks the dialog
/// while it is still fading out ("used after being disposed").
void disposeAfterDialog(Iterable<ChangeNotifier> controllers) {
  final list = controllers.toList();
  Future<void>.delayed(const Duration(milliseconds: 600), () {
    for (final c in list) {
      c.dispose();
    }
  });
}
