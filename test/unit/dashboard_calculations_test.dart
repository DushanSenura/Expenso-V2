import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_layout.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction tx(String id, String type, int amt, DateTime at, {String? cat}) =>
    Transaction(
      id: id,
      type: type,
      amountMinor: amt,
      currencyCode: 'LKR',
      accountId: 'a',
      categoryId: cat,
      occurredAt: at,
      createdAt: at,
      updatedAt: at,
    );

void main() {
  test('totals ignore transfers', () {
    final t = totalsOf([
      tx('1', 'income', 1000, DateTime(2026, 1, 1)),
      tx('2', 'expense', 300, DateTime(2026, 1, 2)),
      tx('3', 'transfer', 5000, DateTime(2026, 1, 3)),
    ]);
    expect(t.income, 1000);
    expect(t.expense, 300);
    expect(t.net, 700);
  });

  test('percentChange handles zero base', () {
    expect(percentChange(150, 100), 0.5);
    expect(percentChange(50, 100), -0.5);
    expect(percentChange(10, 0), isNull);
  });

  test('windows', () {
    final now = DateTime(2026, 3, 15, 14);
    final w = windowFor(CashFlowRange.days7, now);
    expect(w.from, DateTime(2026, 3, 9));
    expect(w.to.day, 15);
    final m = monthWindow(now);
    expect(m.from, DateTime(2026, 3, 1));
    expect(m.to.day, 31);
    expect(monthWindow(DateTime(2026, 12, 5)).to.month, 12);
  });

  test('granularity by span', () {
    final d = DateTime(2026, 1, 1);
    expect(granularityFor(d, d.add(const Duration(days: 29))), Granularity.day);
    expect(
      granularityFor(d, d.add(const Duration(days: 89))),
      Granularity.week,
    );
    expect(
      granularityFor(d, d.add(const Duration(days: 364))),
      Granularity.month,
    );
  });

  test('cash flow is zero-filled and bucketed by day', () {
    final from = DateTime(2026, 3, 1);
    final to = endOfDay(DateTime(2026, 3, 7));
    final pts = buildCashFlow(
      [
        tx('1', 'income', 500, DateTime(2026, 3, 2, 9)),
        tx('2', 'expense', 200, DateTime(2026, 3, 2, 18)),
        tx('3', 'expense', 100, DateTime(2026, 3, 7, 23)),
        tx('4', 'expense', 999, DateTime(2026, 3, 9)), // outside
      ],
      from,
      to,
    );
    expect(pts.length, 7);
    expect(pts[1].income, 500);
    expect(pts[1].expense, 200);
    expect(pts[6].expense, 100);
    expect(pts.fold<int>(0, (a, p) => a + p.expense), 300);
  });

  test('weekly buckets align to week start', () {
    final from = DateTime(2026, 1, 1); // Thursday
    final to = endOfDay(DateTime(2026, 3, 31));
    final pts = buildCashFlow([], from, to);
    expect(pts.first.start.weekday, DateTime.monday);
    final sun = buildCashFlow([], from, to, weekStartDay: DateTime.sunday);
    expect(sun.first.start.weekday, DateTime.sunday);
  });

  test('spending by category uses split parts', () {
    final txs = [
      tx('1', 'expense', 1000, DateTime(2026, 1, 1), cat: 'food'),
      tx('2', 'expense', 900, DateTime(2026, 1, 2)), // split
      tx('3', 'income', 5000, DateTime(2026, 1, 3), cat: 'salary'),
    ];
    final splits = [
      const TransactionSplit(
        id: 's1',
        transactionId: '2',
        categoryId: 'food',
        amountMinor: 400,
      ),
      const TransactionSplit(
        id: 's2',
        transactionId: '2',
        categoryId: 'fun',
        amountMinor: 500,
      ),
    ];
    final r = spendingByCategory(txs, splits);
    expect(r.map((s) => (s.categoryId, s.amountMinor)).toList(), [
      ('food', 1400),
      ('fun', 500),
    ]);
  });

  test('greeting', () {
    expect(greetingFor(DateTime(2026, 1, 1, 8)), 'Good morning');
    expect(greetingFor(DateTime(2026, 1, 1, 13)), 'Good afternoon');
    expect(greetingFor(DateTime(2026, 1, 1, 19)), 'Good evening');
  });

  group('layout persistence', () {
    test('round trips order, visibility and compact', () {
      final l = DashboardLayout.defaults().copyWith(
        sections: [
          const SectionConfig(DashboardSection.recent),
          const SectionConfig(DashboardSection.balance, visible: false),
          ...DashboardLayout.defaults().sections.where(
            (s) =>
                s.id != DashboardSection.recent &&
                s.id != DashboardSection.balance,
          ),
        ],
        compact: true,
      );
      final back = DashboardLayout.decode(l.encode());
      expect(back.sections.first.id, DashboardSection.recent);
      expect(back.visibleIds.contains(DashboardSection.balance), isFalse);
      expect(back.compact, isTrue);
    });

    test('tolerates unknown, missing and corrupt data', () {
      final partial = DashboardLayout.decode(
        '{"sections":[{"id":"nope"},{"id":"recent","visible":true}]}',
      );
      expect(partial.sections.length, DashboardSection.defaultOrder.length);
      expect(partial.sections.first.id, 'recent');
      expect(
        DashboardLayout.decode('garbage').sections.length,
        DashboardSection.defaultOrder.length,
      );
      expect(DashboardLayout.decode(null).compact, isFalse);
    });
  });
}
