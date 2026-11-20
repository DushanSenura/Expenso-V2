import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/money/money.dart';
import '../../accounts/data/account_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../../profile/data/profile_repository.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_calculations.dart';
import '../domain/dashboard_layout.dart';

final dashboardRepositoryProvider = Provider(
  (ref) => DashboardRepository(ref.watch(appDatabaseProvider)),
);

/// Income/expense rows in [window] for the primary currency.
final flowProvider = StreamProvider.family<List<Transaction>, DateWindow>(
  (ref, w) => ref
      .watch(dashboardRepositoryProvider)
      .watchFlow(w.from, w.to, ref.watch(primaryCurrencyProvider).code),
);

final splitsProvider =
    StreamProvider.family<List<TransactionSplit>, DateWindow>(
      (ref, w) => ref
          .watch(dashboardRepositoryProvider)
          .watchSplits(w.from, w.to, ref.watch(primaryCurrencyProvider).code),
    );

final recentTransactionsProvider =
    StreamProvider.family<List<Transaction>, int>(
      (ref, limit) => ref.watch(dashboardRepositoryProvider).watchRecent(limit),
    );

/// Total of accounts counted in totals, in the primary currency only.
/// Accounts in other currencies are excluded until conversion exists.
final totalBalanceProvider = Provider<({Money total, int excluded})>((ref) {
  final cur = ref.watch(primaryCurrencyProvider);
  final list = ref.watch(accountsProvider).value ?? const [];
  var sum = 0;
  var excluded = 0;
  for (final a in list.where((a) => a.account.includeInTotals)) {
    if (a.account.currencyCode == cur.code) {
      sum += a.balanceMinor;
    } else {
      excluded++;
    }
  }
  return (total: Money(sum, cur), excluded: excluded);
});

final weekStartProvider = Provider<int>(
  (ref) => ref.watch(profileProvider).value?.weekStartDay ?? DateTime.monday,
);

final thisMonthProvider = Provider<DateWindow>(
  (ref) => monthWindow(DateTime.now()),
);
final lastMonthProvider = Provider<DateWindow>((ref) {
  final n = DateTime.now();
  return monthWindow(DateTime(n.year, n.month - 1, 1));
});

class CashFlowSelection {
  const CashFlowSelection(this.range, [this.custom]);
  final CashFlowRange range;
  final DateTimeRange? custom;
}

class CashFlowSelectionController extends Notifier<CashFlowSelection> {
  @override
  CashFlowSelection build() => const CashFlowSelection(CashFlowRange.days30);
  void preset(CashFlowRange r) => state = CashFlowSelection(r, state.custom);
  void custom(DateTimeRange r) =>
      state = CashFlowSelection(CashFlowRange.custom, r);
}

final cashFlowSelectionProvider =
    NotifierProvider<CashFlowSelectionController, CashFlowSelection>(
      CashFlowSelectionController.new,
    );

final cashFlowWindowProvider = Provider<DateWindow>((ref) {
  final s = ref.watch(cashFlowSelectionProvider);
  final c = s.custom;
  return windowFor(
    s.range,
    DateTime.now(),
    custom: c == null ? null : (from: startOfDay(c.start), to: endOfDay(c.end)),
  );
});

class DashboardLayoutController extends Notifier<DashboardLayout> {
  static const _key = 'dashboard_layout';

  @override
  DashboardLayout build() => DashboardLayout.decode(
    ref.watch(sharedPreferencesProvider).getString(_key),
  );

  Future<void> _save(DashboardLayout l) async {
    state = l;
    await ref.read(sharedPreferencesProvider).setString(_key, l.encode());
  }

  Future<void> reorder(int from, int to) {
    final list = [...state.sections];
    list.insert(to, list.removeAt(from));
    return _save(state.copyWith(sections: list));
  }

  Future<void> setVisible(String id, bool visible) => _save(
    state.copyWith(
      sections: [
        for (final s in state.sections)
          s.id == id ? s.copyWith(visible: visible) : s,
      ],
    ),
  );

  Future<void> setCompact(bool compact) =>
      _save(state.copyWith(compact: compact));

  Future<void> reset() => _save(DashboardLayout.defaults());
}

final dashboardLayoutProvider =
    NotifierProvider<DashboardLayoutController, DashboardLayout>(
      DashboardLayoutController.new,
    );
