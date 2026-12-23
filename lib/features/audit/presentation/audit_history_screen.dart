import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/audit_repository.dart';
import '../domain/audit_describe.dart';

const _pageSize = 50;

IconData _iconFor(AuditLog l) {
  final g = AuditGroup.of(l.entityType);
  return switch (g) {
    AuditGroup.transactions => Icons.receipt_long_outlined,
    AuditGroup.accounts => Icons.account_balance_wallet_outlined,
    AuditGroup.budgets => Icons.pie_chart_outline,
    AuditGroup.goals => Icons.savings_outlined,
    AuditGroup.obligations => Icons.event_repeat_outlined,
    AuditGroup.organisation => Icons.label_outline,
    AuditGroup.backup => Icons.backup_outlined,
    AuditGroup.security => Icons.lock_outline,
    AuditGroup.settings => Icons.tune,
    null => Icons.history,
  };
}

/// Actions whose detail text contains money figures (hidden in privacy mode).
bool _detailIsFinancial(AuditLog l) => const {
  'contribute',
  'withdraw',
  'adjust_opening_balance',
}.contains(l.action);

String? detailToShow(AuditLog l, {required bool hidden}) {
  final d = l.detail;
  if (d == null || d.isEmpty) return null;
  return hidden && _detailIsFinancial(l) ? 'Hidden (privacy mode is on)' : d;
}

class AuditHistoryScreen extends ConsumerStatefulWidget {
  const AuditHistoryScreen({super.key});
  @override
  ConsumerState<AuditHistoryScreen> createState() => _AuditHistoryScreenState();
}

class _AuditHistoryScreenState extends ConsumerState<AuditHistoryScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  AuditFilter _filter = const AuditFilter();
  int _limit = _pageSize;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _set(AuditFilter f) => setState(() {
    _filter = f;
    _limit = _pageSize;
  });

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _filter.from == null || _filter.to == null
          ? null
          : DateTimeRange(start: _filter.from!, end: _filter.to!),
    );
    if (r == null) return;
    _set(
      _filter.copyWith(
        from: DateTime(r.start.year, r.start.month, r.start.day),
        to: DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final df = AppDates.date();
    final logs = ref.watch(_auditProvider((filter: _filter, limit: _limit)));
    return Scaffold(
      appBar: AppBar(title: const Text('Activity history')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: TextField(
              controller: _search,
              onChanged: (q) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 250),
                  () => _set(_filter.copyWith(query: q)),
                );
              },
              decoration: InputDecoration(
                hintText: 'Search activity',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _filter.query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          _set(_filter.copyWith(query: ''));
                        },
                      ),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppRadii.pill),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: [
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    _filter.from == null
                        ? 'Any date'
                        : '${df.format(_filter.from!)} – ${df.format(_filter.to!)}',
                  ),
                  onPressed: _pickRange,
                ),
                if (_filter.from != null)
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.sm),
                    child: ActionChip(
                      label: const Text('Clear dates'),
                      onPressed: () => _set(_filter.copyWith(clearDates: true)),
                    ),
                  ),
                for (final g in AuditGroup.values)
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.sm),
                    child: FilterChip(
                      label: Text(g.label),
                      selected: _filter.groups.contains(g),
                      onSelected: (on) => _set(
                        _filter.copyWith(
                          groups: on
                              ? {..._filter.groups, g}
                              : ({..._filter.groups}..remove(g)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: logs.when(
              loading: () => const Center(child: BrandLoader()),
              error: (_, _) => ErrorState(
                what: 'the activity history',
                onRetry: () => ref.invalidate(
                  _auditProvider((filter: _filter, limit: _limit)),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.history,
                    title: _filter.isEmpty ? 'No activity yet' : 'No matches',
                    message: _filter.isEmpty
                        ? 'Changes you make in Expenso will be listed here.'
                        : 'Try a different search or clear the filters.',
                  );
                }
                final refs =
                    ref.watch(_referencesProvider(items)).value ?? const {};
                final rows = <Widget>[];
                String? lastDay;
                for (final l in items) {
                  final day = AppDates.weekdayDate().format(l.createdAt);
                  if (day != lastDay) {
                    lastDay = day;
                    rows.add(
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.xs,
                          AppSpacing.md,
                          0,
                          AppSpacing.xs,
                        ),
                        child: Text(day, style: t.labelLarge),
                      ),
                    );
                  }
                  final r = refs[l.id];
                  rows.add(
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: GlassCard(
                        child: ListTile(
                          onTap: () => showAuditDetails(context, ref, l, r),
                          leading: Icon(_iconFor(l)),
                          title: Text(describeActivity(l)),
                          subtitle: Text(
                            [
                              if (r != null) r.label,
                              DateFormat.jm().format(l.createdAt),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                        ),
                      ),
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  children: [
                    ...rows,
                    if (items.length >= _limit)
                      Center(
                        child: TextButton(
                          onPressed: () => setState(() => _limit += _pageSize),
                          child: const Text('Load more'),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'This is a record kept on this device for your reference. '
                      'It is not tamper-proof: restoring a backup replaces it, '
                      'and erasing your data clears it. Secrets such as PINs and '
                      'passwords are never recorded.',
                      style: t.bodySmall?.copyWith(
                        color: context.palette.textSecondary,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

final _auditProvider = StreamProvider.autoDispose
    .family<List<AuditLog>, ({AuditFilter filter, int limit})>(
      (ref, a) =>
          ref.watch(auditRepositoryProvider).watch(a.filter, limit: a.limit),
    );

final _referencesProvider = FutureProvider.autoDispose
    .family<Map<String, AuditReference>, List<AuditLog>>(
      (ref, logs) => ref.watch(auditRepositoryProvider).referencesFor(logs),
    );

/// Full details of one entry, with a link to the record if it still exists.
Future<void> showAuditDetails(
  BuildContext context,
  WidgetRef ref,
  AuditLog l,
  AuditReference? reference,
) {
  final hidden = ref.read(hideBalancesProvider);
  final detail = detailToShow(l, hidden: hidden);
  final isRecordEntry = l.entityId != 'app';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (c) {
      final t = Theme.of(c).textTheme;
      Widget row(String k, String? v) => v == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 110, child: Text(k, style: t.bodySmall)),
                  Expanded(child: SelectableText(v, style: t.bodyMedium)),
                ],
              ),
            );
      return GlassCard(
        radius: AppRadii.lg,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(describeActivity(l), style: t.headlineSmall),
                  const SizedBox(height: AppSpacing.md),
                  row('When', AppDates.date().add_jms().format(l.createdAt)),
                  row('Type', entityLabel(l.entityType)),
                  row('Action', l.action),
                  if (isRecordEntry)
                    row(
                      'Record',
                      reference?.label ?? 'No longer exists (it was deleted)',
                    ),
                  if (isRecordEntry) row('Reference', l.entityId),
                  row('Details', detail),
                  if (reference?.route != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open record'),
                      onPressed: () {
                        Navigator.pop(c);
                        context.push(reference!.route!);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
