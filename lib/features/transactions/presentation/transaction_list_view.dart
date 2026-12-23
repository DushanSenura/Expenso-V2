import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/transaction_tile.dart';
import '../../accounts/data/account_repository.dart';
import '../../categories/data/category_repository.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction_input.dart';
import '../../../design_system/components/brand_loader.dart';

/// Paginated, day-grouped transaction list for a given [filter].
class TransactionListView extends ConsumerStatefulWidget {
  const TransactionListView({super.key, required this.filter});

  factory TransactionListView.forAccount(String accountId) =>
      TransactionListView(
        key: ValueKey('acct-$accountId'),
        filter: TransactionFilter(accountIds: {accountId}),
      );

  final TransactionFilter filter;

  @override
  ConsumerState<TransactionListView> createState() =>
      _TransactionListViewState();
}

class _TransactionListViewState extends ConsumerState<TransactionListView> {
  static const _page = 40;
  int _limit = _page;
  late Stream<List<Transaction>> _stream = _open();

  Stream<List<Transaction>> _open() => ref
      .read(transactionRepositoryProvider)
      .watch(widget.filter, limit: _limit);

  @override
  void didUpdateWidget(TransactionListView old) {
    super.didUpdateWidget(old);
    if (!identical(old.filter, widget.filter)) {
      _limit = _page;
      _stream = _open();
    }
  }

  void _more() => setState(() {
    _limit += _page;
    _stream = _open();
  });

  Future<void> _delete(Transaction tx) async {
    final repo = ref.read(transactionRepositoryProvider);
    final snapshot = await repo.delete(tx.id);
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => repo.restore(snapshot),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final accts = {
      for (final a
          in ref.watch(allAccountsProvider).value ??
              const <AccountWithBalance>[])
        a.account.id: a.account,
    };
    return StreamBuilder<List<Transaction>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => _stream = _open()),
              child: const Text('Could not load transactions. Retry'),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: BrandLoader());
        }
        final list = snap.data!;
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.receipt_long_outlined,
            title: widget.filter.isEmpty
                ? 'No transactions yet'
                : 'No matching transactions',
            message: widget.filter.isEmpty
                ? 'Tap + to record your first income or expense.'
                : 'Try changing or clearing your filters.',
          );
        }
        final rows = _group(list);
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            120,
          ),
          itemCount: rows.length + (list.length >= _limit ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == rows.length) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _more();
              });
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: BrandLoader()),
              );
            }
            final r = rows[i];
            if (r is _Header) return _DayHeader(r);
            final tx = (r as _Row).tx;
            final cat = tx.categoryId == null ? null : cats[tx.categoryId];
            return Dismissible(
              key: ValueKey(tx.id),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: AppSpacing.lg),
                color: Theme.of(context).colorScheme.error,
                child: const Icon(Icons.delete, color: Colors.white),
              ),
              confirmDismiss: (_) async {
                await _delete(tx);
                return false; // the stream removes the row
              },
              child: TransactionTile(
                tx: tx,
                category: cat,
                hidden: ref.watch(hideBalancesProvider),
                title: _title(tx, cat, accts),
                subtitle: _subtitle(tx, accts),
                onTap: () => context.push('/transactions/${tx.id}'),
              ),
            );
          },
        );
      },
    );
  }
}

String transactionTitle(
  Transaction tx,
  Category? cat,
  Map<String, Account> accts,
  bool isSplit,
) {
  if (tx.type == 'transfer') {
    return 'Transfer to ${accts[tx.toAccountId]?.name ?? 'account'}';
  }
  final label = tx.description ?? tx.merchant;
  if (label != null) return label;
  return isSplit ? 'Split expense' : (cat?.name ?? 'Uncategorized');
}

String _title(Transaction tx, Category? cat, Map<String, Account> accts) =>
    transactionTitle(
      tx,
      cat,
      accts,
      tx.type == 'expense' && tx.categoryId == null,
    );

String _subtitle(Transaction tx, Map<String, Account> accts) {
  final time = DateFormat.jm().format(tx.occurredAt);
  return '${accts[tx.accountId]?.name ?? 'Account'} · $time';
}

sealed class _Item {}

class _Header extends _Item {
  _Header(this.day, this.netMinor, this.currency);
  final DateTime day;
  final int? netMinor;
  final Currency? currency;
}

class _Row extends _Item {
  _Row(this.tx);
  final Transaction tx;
}

List<_Item> _group(List<Transaction> list) {
  final out = <_Item>[];
  DateTime? day;
  var bucket = <Transaction>[];
  void flush() {
    if (day == null) return;
    final codes = bucket
        .where((t) => t.type != 'transfer')
        .map((t) => t.currencyCode)
        .toSet();
    int? net;
    Currency? cur;
    if (codes.length == 1) {
      cur = Currency.byCode(codes.first);
      net = bucket.fold<int>(
        0,
        (a, t) => switch (t.type) {
          'income' => a + t.amountMinor,
          'expense' => a - t.amountMinor,
          _ => a,
        },
      );
    }
    out.add(_Header(day, net, cur));
    out.addAll(bucket.map(_Row.new));
  }

  for (final tx in list) {
    final d = DateTime(
      tx.occurredAt.year,
      tx.occurredAt.month,
      tx.occurredAt.day,
    );
    if (day != d) {
      flush();
      day = d;
      bucket = [];
    }
    bucket.add(tx);
  }
  flush();
  return out;
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.h);
  final _Header h;

  String _label() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(h.day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return AppDates.weekdayDate().format(h.day);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Row(
        children: [
          Text(_label(), style: t.bodySmall),
          const Spacer(),
          if (h.netMinor != null)
            Text(Money(h.netMinor!, h.currency!).format(), style: t.bodySmall),
        ],
      ),
    );
  }
}
