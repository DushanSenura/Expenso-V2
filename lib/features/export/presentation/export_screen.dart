import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/file_io.dart';
import '../../accounts/data/account_repository.dart';
import '../../analytics/application/analytics_providers.dart';
import '../../categories/data/category_repository.dart';
import '../../categories/domain/category_tree.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction_input.dart';
import '../domain/csv_export.dart';
import '../domain/pdf_report.dart';

/// Turns the report numbers into the plain data the PDF printer needs.
ReportPdfData pdfDataFrom(
  ReportData d,
  Map<String, String> categoryNames, {
  DateTime? now,
}) {
  final total = d.summary;
  return ReportPdfData(
    title: 'Financial report',
    from: d.window.from,
    to: d.window.to,
    currency: d.currency,
    generatedAt: now ?? DateTime.now(),
    income: total.income,
    expense: total.expense,
    savingsRate: total.savingsRate,
    categories: [
      for (final c in d.spending)
        PdfLine(categoryNames[c.categoryId] ?? 'Category', c.amountMinor),
    ],
    merchants: [
      for (final m in d.merchants) PdfLine(m.name, m.total, note: '${m.count}'),
    ],
    accounts: [
      for (final a in d.accounts)
        if (a.account.currencyCode == d.currency.code)
          PdfLine(a.account.name, a.balanceMinor),
    ],
    assets: d.netWorthNow.assets,
    liabilities: d.netWorthNow.liabilities,
    budgets: [
      for (final b in d.budgets)
        if (b.plan.currencyCode == d.currency.code)
          PdfBudgetLine(b.plan.name, b.spent, b.plan.limitMinor),
    ],
  );
}

class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});
  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  final _types = <String>{};
  final _accounts = <String>{};
  bool _busy = false;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _custom() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
    );
    if (r != null) ref.read(reportSelectionProvider.notifier).custom(r);
  }

  bool _plainAcknowledged = false;

  /// CSV and PDF files are never encrypted; say so once before creating one.
  Future<bool> _confirmPlainFile() async {
    if (_plainAcknowledged) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('This file will not be encrypted'),
        content: const Text(
          'CSV and PDF exports contain your financial details in readable form. '
          'Store or share them only with people and places you trust. '
          'For a private copy of everything, use an encrypted backup instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    _plainAcknowledged = ok == true;
    return _plainAcknowledged;
  }

  Future<void> _csv() async {
    if (!await _confirmPlainFile()) return;
    setState(() => _busy = true);
    try {
      final w = ref.read(reportWindowsProvider).window;
      final accounts = ref.read(allAccountsProvider).value ?? const [];
      final cats = ref.read(allCategoriesProvider).value ?? const [];
      final rows = await ref
          .read(transactionRepositoryProvider)
          .fetchAll(
            TransactionFilter(
              from: w.from,
              to: w.to,
              types: _types,
              accountIds: _accounts,
            ),
          );
      if (rows.isEmpty) return _snack('No transactions match these choices.');
      final tree = CategoryTree(cats);
      final bytes = buildTransactionsCsv(
        rows: rows,
        accountNames: {for (final a in accounts) a.account.id: a.account.name},
        accountCurrencies: {
          for (final a in accounts) a.account.id: a.account.currencyCode,
        },
        categoryNames: {for (final c in cats) c.id: tree.label(c.id)},
      );
      final stamp = DateFormat('yyyyMMdd').format(DateTime.now());
      final saved = await saveBytesAs(
        fileName: 'expenso-transactions-$stamp.csv',
        bytes: bytes,
        mimeType: 'text/csv',
        dialogTitle: 'Save CSV',
      );
      if (mounted && saved) _snack('Exported ${rows.length} transactions.');
    } catch (_) {
      if (mounted) _snack('Could not export the transactions.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<int>?> _pdf() async {
    final data = ref.read(reportDataProvider).value;
    if (data == null) {
      _snack('The report is still loading. Try again in a moment.');
      return null;
    }
    final cats = <String, String>{
      for (final c in ref.read(allCategoriesProvider).value ?? <Category>[])
        c.id: ref.read(categoryTreeProvider).label(c.id),
    };
    return buildReportPdf(pdfDataFrom(data, cats));
  }

  Future<void> _savePdf() async {
    if (!await _confirmPlainFile()) return;
    setState(() => _busy = true);
    try {
      final bytes = await _pdf();
      if (bytes == null) return;
      final stamp = DateFormat('yyyyMMdd').format(DateTime.now());
      final saved = await saveBytesAs(
        fileName: 'expenso-report-$stamp.pdf',
        bytes: Uint8List.fromList(bytes),
        mimeType: 'application/pdf',
        dialogTitle: 'Save report',
      );
      if (mounted && saved) _snack('Report saved.');
    } catch (_) {
      if (mounted) _snack('Could not create the report.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printPdf() async {
    final bytes = await _pdf();
    if (bytes == null) return;
    try {
      await Printing.layoutPdf(
        onLayout: (_) async => Uint8List.fromList(bytes),
        name: 'Expenso report',
      );
    } catch (_) {
      if (mounted) {
        _snack(
          'Printing is not available on this device. Save the PDF instead.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = ref.watch(reportSelectionProvider);
    final w = ref.watch(reportWindowsProvider).window;
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final t = Theme.of(context).textTheme;
    final df = AppDates.date();
    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Text('Period', style: t.titleMedium),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final r in ReportRange.values)
                  ChoiceChip(
                    label: Text(r.label),
                    selected: sel.range == r,
                    onSelected: (_) => r == ReportRange.custom
                        ? _custom()
                        : ref.read(reportSelectionProvider.notifier).preset(r),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${df.format(w.from)} – ${df.format(w.to)}',
                style: t.bodySmall,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('PDF report', style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Summary, spending by category, merchants, budgets, accounts and net worth for the period.',
              style: t.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Save PDF'),
                    onPressed: _savePdf,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Print / preview'),
                    onPressed: _printPdf,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('Transactions (CSV)', style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Opens in Excel, Numbers or Google Sheets. Leave filters empty to include everything in the period.',
              style: t.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final k in const ['income', 'expense', 'transfer'])
                  FilterChip(
                    label: Text(k[0].toUpperCase() + k.substring(1)),
                    selected: _types.contains(k),
                    onSelected: (v) =>
                        setState(() => v ? _types.add(k) : _types.remove(k)),
                  ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final a in accounts)
                  FilterChip(
                    label: Text(a.account.name),
                    selected: _accounts.contains(a.account.id),
                    onSelected: (v) => setState(
                      () => v
                          ? _accounts.add(a.account.id)
                          : _accounts.remove(a.account.id),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Export CSV'),
              onPressed: _csv,
            ),
          ],
        ),
      ),
    );
  }
}
