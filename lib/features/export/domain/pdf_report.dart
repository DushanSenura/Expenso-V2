import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/app_dates.dart';
import '../../../core/money/money.dart';

class PdfLine {
  const PdfLine(this.label, this.amountMinor, {this.note});
  final String label;
  final int amountMinor;
  final String? note;
}

class PdfBudgetLine {
  const PdfBudgetLine(this.name, this.spentMinor, this.limitMinor);
  final String name;
  final int spentMinor;
  final int limitMinor;
}

/// Everything the printed report shows, as plain data.
class ReportPdfData {
  const ReportPdfData({
    required this.title,
    required this.from,
    required this.to,
    required this.currency,
    required this.generatedAt,
    required this.income,
    required this.expense,
    required this.categories,
    required this.merchants,
    required this.accounts,
    required this.assets,
    required this.liabilities,
    required this.budgets,
    this.savingsRate,
  });
  final String title;
  final DateTime from;
  final DateTime to;
  final Currency currency;
  final DateTime generatedAt;
  final int income;
  final int expense;
  final double? savingsRate;
  final List<PdfLine> categories;
  final List<PdfLine> merchants;
  final List<PdfLine> accounts;
  final int assets;
  final int liabilities;
  final List<PdfBudgetLine> budgets;
  int get net => income - expense;
}

const _brand = PdfColor.fromInt(0xFF2563EB);
const _cyan = PdfColor.fromInt(0xFF22D3EE);
const _muted = PdfColor.fromInt(0xFF64748B);

/// Money for print: always the currency code, never a symbol, because the
/// built-in PDF fonts lack glyphs for symbols such as the rupee sign.
String pdfMoney(int minor, Currency c) =>
    '${c.code} ${Money(minor, c).format(withSymbol: false)}';

/// Builds a branded A4 report. Pure function of [d]; no network, no fonts to
/// download.
Future<Uint8List> buildReportPdf(ReportPdfData d) async {
  final doc = pw.Document(
    title: d.title,
    author: 'Expenso V2 by NovaCore Techs',
    creator: 'Expenso V2',
  );
  final df = AppDates.date();
  String m(int v) => pdfMoney(v, d.currency);

  pw.Widget heading(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Text(
      t,
      style: pw.TextStyle(
        fontSize: 13,
        fontWeight: pw.FontWeight.bold,
        color: _brand,
      ),
    ),
  );

  pw.Widget table(List<List<String>> rows, {List<String>? header}) =>
      pw.TableHelper.fromTextArray(
        headers: header,
        data: rows,
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 9),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
        cellAlignments: {
          for (var i = 1; i < (header?.length ?? 2); i++)
            i: pw.Alignment.centerRight,
        },
        border: pw.TableBorder(
          horizontalInside: const pw.BorderSide(
            color: PdfColors.grey300,
            width: 0.5,
          ),
        ),
      );

  final total = d.categories.fold<int>(0, (a, c) => a + c.amountMinor);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
      header: (ctx) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 8),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _cyan, width: 2)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Expenso V2',
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
                color: _brand,
              ),
            ),
            pw.Text(
              'NovaCore Techs',
              style: const pw.TextStyle(fontSize: 9, color: _muted),
            ),
          ],
        ),
      ),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Generated ${AppDates.date().add_jm().format(d.generatedAt)} on this device',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
          pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ],
      ),
      build: (ctx) => [
        pw.SizedBox(height: 8),
        pw.Text(
          d.title,
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '${df.format(d.from)} – ${df.format(d.to)} · all amounts in ${d.currency.code}',
          style: const pw.TextStyle(fontSize: 10, color: _muted),
        ),
        heading('Summary'),
        table([
          ['Income', m(d.income)],
          ['Expenses', m(d.expense)],
          ['Net cash flow', m(d.net)],
          [
            'Savings rate',
            d.savingsRate == null
                ? 'n/a (no income)'
                : '${(d.savingsRate! * 100).round()}%',
          ],
        ]),
        heading('Spending by category'),
        if (d.categories.isEmpty)
          pw.Text(
            'No spending in this period.',
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          )
        else ...[
          for (final c in d.categories.take(10))
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                children: [
                  pw.SizedBox(
                    width: 110,
                    child: pw.Text(
                      c.label,
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Stack(
                      children: [
                        pw.Container(height: 8, color: PdfColors.grey200),
                        pw.Container(
                          height: 8,
                          width: total == 0 ? 0 : 300 * (c.amountMinor / total),
                          color: _cyan,
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(
                    width: 120,
                    child: pw.Text(
                      '${m(c.amountMinor)}  ${total == 0 ? 0 : (c.amountMinor * 100 / total).round()}%',
                      textAlign: pw.TextAlign.right,
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (d.merchants.isNotEmpty) ...[
          heading('Top merchants'),
          table(
            [
              for (final x in d.merchants.take(10))
                [x.label, x.note ?? '', m(x.amountMinor)],
            ],
            header: ['Merchant', 'Visits', 'Spent'],
          ),
        ],
        if (d.budgets.isNotEmpty) ...[
          heading('Budgets'),
          table(
            [
              for (final b in d.budgets)
                [
                  b.name,
                  m(b.spentMinor),
                  m(b.limitMinor),
                  '${(b.spentMinor * 100 / b.limitMinor).round()}%',
                ],
            ],
            header: ['Budget', 'Spent', 'Limit', 'Used'],
          ),
        ],
        heading('Accounts and net worth'),
        table([
          for (final a in d.accounts) [a.label, m(a.amountMinor)],
          ['Total assets', m(d.assets)],
          ['Total liabilities', m(d.liabilities)],
          ['Net worth', m(d.assets - d.liabilities)],
        ]),
        pw.SizedBox(height: 14),
        pw.Text(
          'Figures come from the records stored on this device and cover accounts counted in totals, in '
          '${d.currency.code}. Fixed deposits are included at principal. This report is a personal '
          'summary, not financial advice.',
          style: const pw.TextStyle(fontSize: 8, color: _muted),
        ),
      ],
    ),
  );
  return doc.save();
}
