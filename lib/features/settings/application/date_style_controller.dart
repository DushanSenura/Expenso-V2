import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/utils/app_dates.dart';

/// The user's date display preference, persisted across launches. Keeps
/// [AppDates.style] (read by every formatter) in step with the stored choice.
class DateStyleController extends Notifier<DateStyle> {
  static const key = 'date_style';

  @override
  DateStyle build() {
    final s = DateStyle.parse(
      ref.watch(sharedPreferencesProvider).getString(key),
    );
    AppDates.style = s;
    return s;
  }

  Future<void> set(DateStyle s) async {
    AppDates.style = s;
    state = s;
    await ref.read(sharedPreferencesProvider).setString(key, s.name);
  }
}

final dateStyleProvider = NotifierProvider<DateStyleController, DateStyle>(
  DateStyleController.new,
);
