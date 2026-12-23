import 'package:flutter/material.dart';

import '../../../core/utils/app_dates.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../settings/application/privacy_controller.dart';
import '../../subscriptions/data/subscription_repository.dart';
import '../../subscriptions/domain/subscription_analytics.dart';
import '../data/bill_repository.dart';
import '../data/payment_recorder.dart';
import '../domain/bill_status.dart';
import '../../../design_system/components/brand_loader.dart';

Color billStatusColor(BillStatus s) => switch (s) {
  BillStatus.paid => AppColors.success,
  BillStatus.upcoming => AppColors.cyan,
  BillStatus.dueSoon => AppColors.warning,
  BillStatus.overdue => AppColors.error,
};

/// Detail screen shared by bills and subscriptions.
class ObligationDetailScreen extends ConsumerWidget {
  const ObligationDetailScreen({
    super.key,
    required this.kind,
    required this.id,
  });
  final String kind;
  final String id;

  bool get _isBill => kind == ObligationKind.bill;

  Future<void> _pay(
    BuildContext context,
    WidgetRef ref, {
    required int amount,
    required Currency cur,
    required bool hasAccount,
    required String title,
  }) async {
    final ctl = TextEditingController(
      text: Money(amount, cur).toDecimalString(),
    );
    var record = hasAccount;
    String? error;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => GlassAlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount (${cur.code})',
                  errorText: error,
                ),
              ),
              if (hasAccount)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Record as an expense'),
                  subtitle: const Text('Turn off if it was already recorded'),
                  value: record,
                  onChanged: (v) => setState(() => record = v),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  final v = Money.parse(ctl.text, cur).minorUnits;
                  if (_isBill) {
                    await ref
                        .read(billRepositoryProvider)
                        .markPaid(id, amountMinor: v, recordExpense: record);
                  } else {
                    await ref
                        .read(subscriptionRepositoryProvider)
                        .recordRenewal(
                          id,
                          amountMinor: v,
                          recordExpense: record,
                        );
                  }
                  if (c.mounted) Navigator.pop(c);
                } on FinanceException catch (e) {
                  setState(() => error = e.message);
                } on FormatException catch (e) {
                  setState(() => error = e.message);
                }
              },
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    disposeAfterDialog([ctl]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final df = AppDates.weekdayDate();
    final now = DateTime.now();

    final Bill? bill = _isBill ? ref.watch(billProvider(id)).value : null;
    final Subscription? sub = _isBill
        ? null
        : ref.watch(subscriptionProvider(id)).value;
    final payments =
        (_isBill
                ? ref.watch(billPaymentsProvider(id))
                : ref.watch(subscriptionPaymentsProvider(id)))
            .value ??
        const <ObligationPayment>[];
    if (bill == null && sub == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      );
    }

    final name = bill?.name ?? sub!.name;
    final cur = Currency.byCode(bill?.currencyCode ?? sub!.currencyCode);
    final amount = bill?.amountMinor ?? sub!.amountMinor;
    final due = bill?.nextDue ?? sub?.nextRenewal;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();

    final status = bill == null
        ? null
        : billStatus(
            nextDue: bill.nextDue,
            reminderDays: bill.reminderDays,
            now: now,
          );
    final canPay = bill != null
        ? bill.nextDue != null && !bill.isArchived
        : sub!.isActive;

    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push(
              _isBill ? '/bills/$id/edit' : '/subscriptions/$id/edit',
            ),
          ),
          if (bill != null)
            IconButton(
              tooltip: bill.isArchived ? 'Restore' : 'Archive',
              icon: Icon(
                bill.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
              onPressed: () => ref
                  .read(billRepositoryProvider)
                  .setArchived(id, !bill.isArchived),
            )
          else
            IconButton(
              tooltip: sub!.isActive ? 'Cancel subscription' : 'Resume',
              icon: Icon(
                sub.isActive
                    ? Icons.cancel_outlined
                    : Icons.play_circle_outline,
              ),
              onPressed: () => ref
                  .read(subscriptionRepositoryProvider)
                  .setActive(id, !sub.isActive),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ClayCard(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fmt(amount), style: t.displayLarge),
                const SizedBox(height: AppSpacing.sm),
                if (status != null)
                  Chip(
                    label: Text(status.label),
                    backgroundColor: billStatusColor(
                      status,
                    ).withValues(alpha: 0.2),
                  ),
                if (sub != null && !sub.isActive)
                  Text(
                    'Cancelled${sub.cancelledAt == null ? '' : ' on ${AppDates.date().format(sub.cancelledAt!)}'}',
                    style: t.bodySmall,
                  ),
                if (due != null)
                  Text('${_isBill ? 'Due' : 'Renews'} ${df.format(due)}'),
                Text(
                  bill != null
                      ? (bill.recurrence == 'none'
                            ? 'One-off'
                            : 'Repeats ${Frequency.parse(bill.recurrence).label.toLowerCase()}')
                      : 'Billed ${Frequency.parse(sub!.cycle).label.toLowerCase()}',
                  style: t.bodySmall,
                ),
                if (sub != null) ...[
                  Text(
                    '≈ ${fmt(subscriptionMonthly(sub))} per month · ${fmt(subscriptionAnnual(sub))} per year',
                    style: t.bodySmall,
                  ),
                ],
                if ((bill?.notes ?? sub?.notes) != null)
                  Text(bill?.notes ?? sub!.notes!, style: t.bodySmall),
              ],
            ),
          ),
          if (canPay) ...[
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(_isBill ? 'Mark as paid' : 'Record renewal payment'),
              onPressed: () => _pay(
                context,
                ref,
                amount: amount,
                cur: cur,
                hasAccount: (bill?.accountId ?? sub?.accountId) != null,
                title: _isBill ? 'Mark as paid' : 'Record renewal',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            _isBill ? 'Payment history' : 'Payment history & price changes',
            style: t.titleMedium,
          ),
          if (payments.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text('No payments recorded yet.', style: t.bodySmall),
            ),
          for (var i = 0; i < payments.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(fmt(payments[i].amountMinor)),
              subtitle: Text(
                'Due ${AppDates.date().format(payments[i].dueDate)} · paid ${AppDates.date().format(payments[i].paidAt)}'
                '${i + 1 < payments.length && payments[i].amountMinor != payments[i + 1].amountMinor ? ' · price changed' : ''}',
              ),
              onTap: payments[i].transactionId == null
                  ? null
                  : () => context.push(
                      '/transactions/${payments[i].transactionId}',
                    ),
            ),
        ],
      ),
    );
  }
}
