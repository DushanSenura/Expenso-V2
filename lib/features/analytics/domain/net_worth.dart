import '../../../core/database/app_database.dart';

class NetWorthPoint {
  const NetWorthPoint(this.date, this.assets, this.liabilities);
  final DateTime date;
  final int assets;
  final int liabilities;
  int get net => assets - liabilities;
}

int _effect(Transaction t, String accountId) {
  switch (t.type) {
    case 'income':
      return t.accountId == accountId ? t.amountMinor : 0;
    case 'expense':
      return t.accountId == accountId ? -t.amountMinor : 0;
    case 'transfer':
      var v = 0;
      if (t.accountId == accountId) v -= t.amountMinor;
      if (t.toAccountId == accountId) v += t.toAmountMinor ?? t.amountMinor;
      return v;
  }
  return 0;
}

/// Assets minus liabilities as of [at], in one currency.
///
///  * accounts count only if "include in totals" is on and they use
///    [currencyCode];
///  * an account appears from its creation (or its first transaction);
///  * a liability account's negative balance is a liability, any positive
///    balance counts as an asset;
///  * fixed deposits count at principal until closed. Interest is not
///    added, so the figure never overstates what is certain.
NetWorthPoint netWorthAt({
  required DateTime at,
  required String currencyCode,
  required Iterable<Account> accounts,
  required Iterable<Transaction> transactions,
  required Iterable<FixedDeposit> deposits,
}) {
  var assets = 0;
  var liabilities = 0;
  final txs = transactions.where((t) => !t.occurredAt.isAfter(at)).toList();
  for (final a in accounts) {
    if (!a.includeInTotals || a.currencyCode != currencyCode) continue;
    final firstTx = transactions
        .where((t) => t.accountId == a.id || t.toAccountId == a.id)
        .map((t) => t.occurredAt)
        .fold<DateTime?>(null, (m, d) => m == null || d.isBefore(m) ? d : m);
    final from = firstTx != null && firstTx.isBefore(a.createdAt)
        ? firstTx
        : a.createdAt;
    if (from.isAfter(at)) continue;
    var bal = a.openingBalanceMinor;
    for (final t in txs) {
      bal += _effect(t, a.id);
    }
    if (a.isLiability) {
      if (bal < 0) {
        liabilities += -bal;
      } else {
        assets += bal;
      }
    } else {
      assets += bal;
    }
  }
  for (final f in deposits) {
    if (f.currencyCode != currencyCode) continue;
    final started = !f.startDate.isAfter(at);
    final open = f.closedAt == null || at.isBefore(f.closedAt!);
    if (started && open) assets += f.principalMinor;
  }
  return NetWorthPoint(at, assets, liabilities);
}

/// Net worth at the end of each month from [from]'s month to [to]'s month
/// (the last point is [to] itself, so it reflects today).
List<NetWorthPoint> netWorthHistory({
  required DateTime from,
  required DateTime to,
  required String currencyCode,
  required Iterable<Account> accounts,
  required Iterable<Transaction> transactions,
  required Iterable<FixedDeposit> deposits,
}) {
  final out = <NetWorthPoint>[];
  var m = DateTime(from.year, from.month, 1);
  final last = DateTime(to.year, to.month, 1);
  while (!m.isAfter(last)) {
    final end = DateTime(
      m.year,
      m.month + 1,
      1,
    ).subtract(const Duration(milliseconds: 1));
    final at = end.isAfter(to) ? to : end;
    out.add(
      netWorthAt(
        at: at,
        currencyCode: currencyCode,
        accounts: accounts,
        transactions: transactions,
        deposits: deposits,
      ),
    );
    m = DateTime(m.year, m.month + 1, 1);
  }
  return out;
}

/// Per-account totals pre-computed by the database, so net worth can be found
/// without loading every transaction into memory.
///
/// For each account: the date of its first transaction (as source or
/// destination), and the sum of its transaction effects up to each date in
/// [ats]. Equivalent to what [netWorthAt] derives from the full list.
class Ledger {
  const Ledger({
    required this.ats,
    required this.firstTx,
    required this.effects,
    this.earliest,
  });

  /// The dates the effects were summed to, ascending.
  final List<DateTime> ats;
  final Map<String, DateTime> firstTx;

  /// account id -> cumulative effect up to `ats[i]`.
  final Map<String, List<int>> effects;

  /// Date of the oldest transaction of any account, if there is one.
  final DateTime? earliest;
}

/// The month-end dates (the last one is [to] itself) that
/// [netWorthHistory] reports on, from [from]'s month to [to]'s month.
List<DateTime> netWorthDates(DateTime from, DateTime to) {
  final out = <DateTime>[];
  var m = DateTime(from.year, from.month, 1);
  final last = DateTime(to.year, to.month, 1);
  while (!m.isAfter(last)) {
    final end = DateTime(
      m.year,
      m.month + 1,
      1,
    ).subtract(const Duration(milliseconds: 1));
    out.add(end.isAfter(to) ? to : end);
    m = DateTime(m.year, m.month + 1, 1);
  }
  return out;
}

/// Same rules as [netWorthAt], one point per date in `ledger.ats`.
List<NetWorthPoint> netWorthSeries({
  required Ledger ledger,
  required String currencyCode,
  required Iterable<Account> accounts,
  required Iterable<FixedDeposit> deposits,
}) {
  final out = <NetWorthPoint>[];
  for (var i = 0; i < ledger.ats.length; i++) {
    final at = ledger.ats[i];
    var assets = 0;
    var liabilities = 0;
    for (final a in accounts) {
      if (!a.includeInTotals || a.currencyCode != currencyCode) continue;
      final firstTx = ledger.firstTx[a.id];
      final from = firstTx != null && firstTx.isBefore(a.createdAt)
          ? firstTx
          : a.createdAt;
      if (from.isAfter(at)) continue;
      final bal = a.openingBalanceMinor + (ledger.effects[a.id]?[i] ?? 0);
      if (a.isLiability) {
        if (bal < 0) {
          liabilities += -bal;
        } else {
          assets += bal;
        }
      } else {
        assets += bal;
      }
    }
    for (final f in deposits) {
      if (f.currencyCode != currencyCode) continue;
      final started = !f.startDate.isAfter(at);
      final open = f.closedAt == null || at.isBefore(f.closedAt!);
      if (started && open) assets += f.principalMinor;
    }
    out.add(NetWorthPoint(at, assets, liabilities));
  }
  return out;
}
