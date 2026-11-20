import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../../../core/money/money.dart';
import '../../transactions/domain/transaction_input.dart';

/// Escapes one CSV text field.
///
/// Spreadsheet programs run cells that start with `=`, `+`, `-`, `@`, tab or
/// carriage return as formulas, so those get a leading apostrophe (OWASP CSV
/// injection guidance). Fields with commas, quotes or line breaks are quoted.
String csvText(String? value) {
  if (value == null || value.isEmpty) return '';
  var v = value;
  if ('=+-@\t\r'.contains(v[0])) v = "'$v";
  if (v.contains(RegExp(r'[",\r\n]'))) v = '"${v.replaceAll('"', '""')}"';
  return v;
}

const csvHeader = [
  'Date',
  'Type',
  'Amount',
  'Currency',
  'Account',
  'To account',
  'Amount received',
  'Category',
  'Merchant',
  'Description',
  'Notes',
  'Tags',
  'Splits',
  'Has receipt',
];

/// Builds a CSV (UTF-8 with BOM so Excel reads accents and symbols).
///
/// Amounts are plain decimals without symbols; the sign is carried by the
/// Type column (income/expense/transfer).
Uint8List buildTransactionsCsv({
  required Iterable<TransactionDetail> rows,
  required Map<String, String> accountNames,
  required Map<String, String> categoryNames,
  Map<String, String> accountCurrencies = const {},
}) {
  final df = DateFormat('yyyy-MM-dd HH:mm');
  final sb = StringBuffer(csvHeader.join(','))..write('\r\n');
  for (final d in rows) {
    final t = d.tx;
    final cur = Currency.byCode(t.currencyCode);
    final received = t.toAmountMinor == null
        ? ''
        : Money(
            t.toAmountMinor!,
            Currency.byCode(accountCurrencies[t.toAccountId] ?? t.currencyCode),
          ).toDecimalString();
    final splits = d.splits
        .map(
          (s) =>
              '${categoryNames[s.categoryId] ?? 'Category'}: ${Money(s.amountMinor, cur).toDecimalString()}',
        )
        .join('; ');
    sb
      ..write(csvText(df.format(t.occurredAt)))
      ..write(',${csvText(t.type)}')
      ..write(',${Money(t.amountMinor, cur).toDecimalString()}')
      ..write(',${csvText(t.currencyCode)}')
      ..write(',${csvText(accountNames[t.accountId])}')
      ..write(
        ',${csvText(t.toAccountId == null ? null : accountNames[t.toAccountId])}',
      )
      ..write(',$received')
      ..write(
        ',${csvText(t.categoryId == null ? null : categoryNames[t.categoryId])}',
      )
      ..write(',${csvText(t.merchant)}')
      ..write(',${csvText(t.description)}')
      ..write(',${csvText(t.notes)}')
      ..write(',${csvText(d.tagNames.join('; '))}')
      ..write(',${csvText(splits)}')
      ..write(',${t.receiptFile == null ? 'no' : 'yes'}')
      ..write('\r\n');
  }
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(sb.toString())]);
}
