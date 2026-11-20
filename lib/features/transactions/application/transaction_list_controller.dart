import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/transaction_input.dart';

/// The active search/filter for the main history screen.
class TransactionFilterController extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => const TransactionFilter();
  void set(TransactionFilter f) => state = f;
  void clear() => state = const TransactionFilter();
}

final transactionFilterProvider =
    NotifierProvider<TransactionFilterController, TransactionFilter>(
      TransactionFilterController.new,
    );
