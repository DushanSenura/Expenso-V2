import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import 'profile_repository.dart';

/// The user's primary currency (defaults to LKR until a profile exists).
final primaryCurrencyProvider = Provider<Currency>((ref) {
  final code = ref.watch(profileProvider).value?.currencyCode;
  return code == null ? Currency.lkr : Currency.byCode(code);
});
