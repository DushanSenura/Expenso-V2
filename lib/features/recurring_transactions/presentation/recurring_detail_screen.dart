import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/recurring_service.dart';
import '../domain/recurrence.dart';
import '../../../design_system/components/brand_loader.dart';

class RecurringDetailScreen extends ConsumerWidget {
  const RecurringDetailScreen({super.key, required this.ruleId});
  final String ruleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(recurringRuleProvider(ruleId)).value;
    final occ = ref.watch(ruleOccurrencesProvider(ruleId)).value ?? const [];
    final hidden = ref.watch(hideBalancesProvider);
    if (r == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      );
    }
    final t = Theme.of(context).textTheme;
    final cur = Currency.byCode(r.currencyCode);
    final df = AppDates.date();
    final svc = ref.read(recurringServiceProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(r.name),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/recurring/$ruleId/edit'),
          ),
          IconButton(
            tooltip: r.isPaused ? 'Resume' : 'Pause',
            icon: Icon(r.isPaused ? Icons.play_arrow : Icons.pause),
            onPressed: () => svc.setPaused(ruleId, !r.isPaused),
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
                Text(
                  hidden ? '••••' : Money(r.amountMinor, cur).format(),
                  style: t.displayLarge,
                ),
                Text(
                  '${r.type == 'income' ? 'Income' : 'Expense'} · ${Frequency.parse(r.frequency).label}',
                ),
                Text(r.isPaused ? 'Paused' : 'Next: ${df.format(r.nextDue)}'),
                Text(
                  'Starts ${df.format(r.startDate)}${r.endDate == null ? '' : ' · ends ${df.format(r.endDate!)}'}',
                  style: t.bodySmall,
                ),
                Text(
                  r.autoPost ? 'Posts automatically' : 'Asks for confirmation',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('History', style: t.titleMedium),
          if (occ.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text('Nothing due yet.', style: t.bodySmall),
            ),
          for (final o in occ)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (o.status) {
                'posted' => Icons.check_circle_outline,
                'skipped' => Icons.block,
                _ => Icons.hourglass_empty,
              }, color: o.status == 'posted' ? AppColors.success : null),
              title: Text(df.format(o.dueDate)),
              subtitle: Text(o.status[0].toUpperCase() + o.status.substring(1)),
              trailing: o.status == 'pending'
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Skip',
                          icon: const Icon(Icons.close),
                          onPressed: () => svc.skip(o.id),
                        ),
                        IconButton(
                          tooltip: 'Post now',
                          icon: const Icon(Icons.check),
                          onPressed: () => svc.confirm(o.id),
                        ),
                      ],
                    )
                  : null,
              onTap: o.transactionId == null
                  ? null
                  : () => context.push('/transactions/${o.transactionId}'),
            ),
        ],
      ),
    );
  }
}
