import '../../bills/data/payment_rollback.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';

class TxType {
  const TxType._();
  static const income = 'income';
  static const expense = 'expense';
  static const transfer = 'transfer';
}

class SplitInput {
  const SplitInput(this.categoryId, this.amountMinor);
  final String categoryId;
  final int amountMinor;
}

/// Everything needed to create or replace a transaction.
class TransactionInput {
  const TransactionInput({
    required this.type,
    required this.amountMinor,
    required this.currencyCode,
    required this.accountId,
    required this.occurredAt,
    this.toAccountId,
    this.toAmountMinor,
    this.categoryId,
    this.merchant,
    this.description,
    this.notes,
    this.receiptFile,
    this.tags = const [],
    this.splits = const [],
  });

  final String type;
  final int amountMinor;
  final String currencyCode;
  final String accountId;
  final String? toAccountId;

  /// Amount credited to the destination for cross-currency transfers.
  final int? toAmountMinor;
  final String? categoryId;
  final String? merchant;
  final String? description;
  final String? notes;

  /// Name of an attached receipt image in the receipts folder.
  final String? receiptFile;
  final DateTime occurredAt;
  final List<String> tags;
  final List<SplitInput> splits;

  /// Throws [FinanceException] describing the first broken rule.
  void validate({required Account from, Account? to}) {
    if (amountMinor <= 0) {
      throw const FinanceException('Amount must be greater than zero.');
    }
    if (currencyCode != from.currencyCode) {
      throw const FinanceException(
        'Transaction currency must match the account currency.',
      );
    }
    switch (type) {
      case TxType.transfer:
        if (to == null || toAccountId == null) {
          throw const FinanceException('Choose a destination account.');
        }
        if (to.id == from.id) {
          throw const FinanceException(
            'Source and destination accounts must differ.',
          );
        }
        if (splits.isNotEmpty || categoryId != null) {
          throw const FinanceException('Transfers cannot have categories.');
        }
        final cross = to.currencyCode != from.currencyCode;
        if (cross && (toAmountMinor == null || toAmountMinor! <= 0)) {
          throw const FinanceException(
            'Enter the amount received for a cross-currency transfer.',
          );
        }
        if (!cross && toAmountMinor != null) {
          throw const FinanceException(
            'Received amount is only for cross-currency transfers.',
          );
        }
      case TxType.income:
      case TxType.expense:
        if (toAccountId != null || toAmountMinor != null) {
          throw const FinanceException(
            'Only transfers have a destination account.',
          );
        }
        if (splits.isNotEmpty) {
          if (type != TxType.expense) {
            throw const FinanceException('Only expenses can be split.');
          }
          if (splits.length < 2) {
            throw const FinanceException('A split needs at least two parts.');
          }
          if (splits.any((s) => s.amountMinor <= 0)) {
            throw const FinanceException('Each split must be above zero.');
          }
          final sum = splits.fold<int>(0, (a, s) => a + s.amountMinor);
          if (sum != amountMinor) {
            throw const FinanceException(
              'Split amounts must add up to the total amount.',
            );
          }
          if (categoryId != null) {
            throw const FinanceException(
              'A split transaction has no single category.',
            );
          }
        } else if (categoryId == null) {
          throw const FinanceException('Choose a category.');
        }
      default:
        throw FinanceException('Unknown transaction type: $type');
    }
  }
}

class TransactionDetail {
  const TransactionDetail(
    this.tx,
    this.splits,
    this.tagIds,
    this.tagNames, {
    this.payments = const [],
    this.occurrences = const [],
    this.dueRollbacks = const [],
    this.allocations = const [],
  });
  final Transaction tx;

  /// Bill/subscription due dates moved back when this was deleted.
  final List<DueRollback> dueRollbacks;

  /// Pending savings-rule allocations that were removed with this income.
  final List<RuleAllocation> allocations;

  /// Bill/subscription payment records that point at this transaction.
  final List<ObligationPayment> payments;

  /// Recurring occurrences that were posted as this transaction.
  final List<RecurringOccurrence> occurrences;
  final List<TransactionSplit> splits;
  final List<String> tagIds;
  final List<String> tagNames;
}

class TransactionFilter {
  const TransactionFilter({
    this.query = '',
    this.types = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.tagIds = const {},
    this.tagMatchAll = false,
    this.merchants = const {},
    this.from,
    this.to,
    this.minMinor,
    this.maxMinor,
  });

  final String query;
  final Set<String> types;
  final Set<String> accountIds;
  final Set<String> categoryIds;
  final Set<String> tagIds;

  /// With several tags: true = the transaction must carry all of them,
  /// false = any one of them.
  final bool tagMatchAll;

  /// Merchant names (matched case-insensitively).
  final Set<String> merchants;
  final DateTime? from;

  /// Inclusive upper bound (end of the selected day).
  final DateTime? to;
  final int? minMinor;
  final int? maxMinor;

  bool get isEmpty =>
      query.isEmpty &&
      types.isEmpty &&
      accountIds.isEmpty &&
      categoryIds.isEmpty &&
      tagIds.isEmpty &&
      merchants.isEmpty &&
      from == null &&
      to == null &&
      minMinor == null &&
      maxMinor == null;

  TransactionFilter copyWith({
    String? query,
    Set<String>? types,
    Set<String>? accountIds,
    Set<String>? categoryIds,
    Set<String>? tagIds,
    bool? tagMatchAll,
    Set<String>? merchants,
    DateTime? from,
    DateTime? to,
    int? minMinor,
    int? maxMinor,
    bool clearDates = false,
    bool clearAmounts = false,
  }) => TransactionFilter(
    query: query ?? this.query,
    types: types ?? this.types,
    accountIds: accountIds ?? this.accountIds,
    categoryIds: categoryIds ?? this.categoryIds,
    tagIds: tagIds ?? this.tagIds,
    tagMatchAll: tagMatchAll ?? this.tagMatchAll,
    merchants: merchants ?? this.merchants,
    from: clearDates ? null : (from ?? this.from),
    to: clearDates ? null : (to ?? this.to),
    minMinor: clearAmounts ? null : (minMinor ?? this.minMinor),
    maxMinor: clearAmounts ? null : (maxMinor ?? this.maxMinor),
  );
}
