import 'dart:async';

import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Runs every widget test with Flutter's leak tracker on. A test fails if a
/// widget, controller, focus node or animation created during it is never
/// disposed, which catches the most common memory leaks in UI code.
///
/// Known exception: `fl_chart` (third-party) creates TextPainter objects while
/// painting axis labels and tooltips and does not dispose them. Only tests that
/// draw a chart report it, so it is ignored by class name rather than turning
/// the leak check off. `ImageStreamCompleterHandle` is held by Flutter's global
/// image cache (the splash/about logo), as are _LiveImage, Image, ImageInfo and
/// _CachedImage; none is app code.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LeakTesting.enable();
  LeakTesting.settings = LeakTesting.settings.withIgnored(
    classes: const [
      'TextPainter',
      'ImageStreamCompleterHandle',
      '_LiveImage',
      'Image',
      'ImageInfo',
      '_CachedImage',
    ],
  );
  await testMain();
}
