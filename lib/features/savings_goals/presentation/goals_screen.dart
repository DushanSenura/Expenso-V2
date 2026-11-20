import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/category_icon.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/loading_skeleton.dart';
import '../../../design_system/components/money_text.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/goal_repository.dart';

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(goalsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            160,
          ),
          children: [
            Row(
              children: [
                Expanded(child: Text('Savings goals', style: t.headlineMedium)),
                IconButton(
                  tooltip: 'Automatic savings',
                  icon: const Icon(Icons.auto_mode),
                  onPressed: () => context.push('/goals/automation'),
                ),
              ],
            ),
            async.when(
              loading: () => const LoadingSkeleton(height: 120),
              error: (_, _) => Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(goalsProvider),
                  child: const Text('Could not load goals. Retry'),
                ),
              ),
              data: (goals) {
                if (goals.isEmpty) {
                  return const SizedBox(
                    height: 360,
                    child: EmptyState(
                      icon: Icons.flag_outlined,
                      title: 'No savings goals',
                      message:
                          'Create a goal, set a target, and track every contribution.',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final g in goals)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: GoalCard(g: g, hidden: hidden),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class GoalCard extends StatelessWidget {
  const GoalCard({
    super.key,
    required this.g,
    required this.hidden,
    this.compact = false,
  });
  final GoalWithSaved g;
  final bool hidden;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final deadline = g.goal.deadline;
    return ClayCard(
      onTap: () => context.push('/goals/${g.goal.id}'),
      semanticLabel: g.goal.name,
      child: Row(
        children: [
          Hero(
            tag: 'goal-${g.goal.id}',
            child: ProgressRing(
              value: g.ratio,
              color: g.completed ? AppColors.success : AppColors.cyan,
              size: compact ? 56 : 68,
              child: g.completed
                  ? const Icon(Icons.check, color: AppColors.success)
                  : Icon(categoryIconFor(g.goal.iconKey), size: 22),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.goal.name,
                  style: t.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MoneyText(g.saved, hidden: hidden, style: t.bodyMedium),
                    Text(' of ', style: t.bodySmall),
                    MoneyText(g.target, hidden: hidden, style: t.bodySmall),
                  ],
                ),
                Text(
                  '${(g.ratio * 100).round()}%'
                  '${deadline == null ? '' : ' · by ${DateFormat.yMMMd().format(deadline)}'}',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
