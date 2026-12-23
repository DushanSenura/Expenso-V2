import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../analytics/application/analytics_providers.dart';
import '../../../financial_insights/presentation/insight_screens.dart';

/// The most important local insights (alerts first).
class InsightsCard extends ConsumerWidget {
  const InsightsCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(insightsProvider);
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Insights', style: t.titleMedium)),
              TextButton(
                onPressed: () => context.push('/reports/insights'),
                child: const Text('See all'),
              ),
            ],
          ),
          async.when(
            loading: () => const LoadingSkeleton(height: 70),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'insights',
              onRetry: () => ref.invalidate(insightsProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'All clear. Nothing needs your attention right now.',
                    style: t.bodySmall,
                  ),
                );
              }
              return Column(
                children: [
                  for (final i in list.take(compact ? 2 : 3))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        insightIcon(i.severity),
                        color: insightColor(i.severity),
                      ),
                      title: Text(i.body),
                      onTap: i.route == null
                          ? null
                          : () => context.push(i.route!),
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
