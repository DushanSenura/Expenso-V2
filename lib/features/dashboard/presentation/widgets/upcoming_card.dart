import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../money_calendar/application/calendar_providers.dart';
import '../../../money_calendar/presentation/money_calendar_screen.dart';
import '../../../profile/data/primary_currency.dart';
import '../../../settings/application/privacy_controller.dart';

/// Bills, subscription renewals and FD maturities in the next 14 days,
/// plus anything overdue.
class UpcomingCard extends ConsumerWidget {
  const UpcomingCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(upcomingObligationsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final primary = ref.watch(primaryCurrencyProvider);
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Upcoming', style: t.titleMedium)),
              TextButton(
                onPressed: () => context.push('/calendar'),
                child: const Text('Calendar'),
              ),
            ],
          ),
          async.when(
            loading: () => const LoadingSkeleton(height: 80),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'upcoming items',
              onRetry: () => ref.invalidate(upcomingObligationsProvider),
            ),
            data: (events) {
              if (events.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'Nothing due in the next 14 days.',
                    style: t.bodySmall,
                  ),
                );
              }
              return Column(
                children: [
                  for (final e in events.take(compact ? 3 : 5))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 6,
                        backgroundColor: kindColor(e.kind),
                      ),
                      title: Text(
                        e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${e.kind.label} · ${AppDates.monthDay().format(e.date)}',
                      ),
                      trailing: e.amountMinor == null
                          ? null
                          : Text(
                              hidden
                                  ? '••••'
                                  : Money(
                                      e.amountMinor!,
                                      Currency.byCode(
                                        e.currencyCode ?? primary.code,
                                      ),
                                    ).format(),
                            ),
                      onTap: e.route == null
                          ? null
                          : () => context.push(e.route!),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
