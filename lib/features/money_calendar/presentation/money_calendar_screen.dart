import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../../design_system/motion/motion_tokens.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../profile/data/primary_currency.dart';
import '../../settings/application/privacy_controller.dart';
import '../application/calendar_providers.dart';
import '../domain/calendar_events.dart';
import '../../../design_system/components/brand_loader.dart';

enum _View { month, week, agenda }

Color kindColor(CalendarKind k) => switch (k) {
  CalendarKind.income => AppColors.income,
  CalendarKind.expense => AppColors.expense,
  CalendarKind.bill => AppColors.warning,
  CalendarKind.subscription => AppColors.lavender,
  CalendarKind.recurring => AppColors.cyan,
  CalendarKind.fdMaturity => AppColors.mint,
  CalendarKind.goalDeadline => AppColors.primaryBlue,
};

class MoneyCalendarScreen extends ConsumerStatefulWidget {
  const MoneyCalendarScreen({super.key});
  @override
  ConsumerState<MoneyCalendarScreen> createState() => _MoneyCalendarState();
}

class _MoneyCalendarState extends ConsumerState<MoneyCalendarScreen> {
  _View _view = _View.month;
  DateTime _focus = startOfDay(DateTime.now());
  DateTime _selected = startOfDay(DateTime.now());

  int get _weekStart => ref.read(weekStartProvider);

  DateWindow get _window {
    switch (_view) {
      case _View.week:
        final s = bucketStart(_focus, Granularity.week, _weekStart);
        return (from: s, to: endOfDay(DateTime(s.year, s.month, s.day + 6)));
      default:
        return monthWindow(_focus);
    }
  }

  void _shift(int dir) => setState(() {
    _focus = _view == _View.week
        ? DateTime(_focus.year, _focus.month, _focus.day + 7 * dir)
        : DateTime(_focus.year, _focus.month + dir, 1);
    if (_view != _View.week) _selected = _focus;
  });

  @override
  Widget build(BuildContext context) {
    final w = _window;
    final events = ref.watch(calendarEventsProvider(w));
    final title = _view == _View.week
        ? '${AppDates.monthDay().format(w.from)} – ${AppDates.monthDay().format(w.to)}'
        : DateFormat.yMMMM().format(_focus);
    return Scaffold(
      appBar: AppBar(title: const Text('Money calendar')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: SegmentedButton<_View>(
              segments: const [
                ButtonSegment(value: _View.month, label: Text('Month')),
                ButtonSegment(value: _View.week, label: Text('Week')),
                ButtonSegment(value: _View.agenda, label: Text('Agenda')),
              ],
              selected: {_view},
              onSelectionChanged: (s) => setState(() {
                _view = s.first;
                _focus = _selected;
              }),
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _shift(-1),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() {
                    _focus = startOfDay(DateTime.now());
                    _selected = _focus;
                  }),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _shift(1),
              ),
            ],
          ),
          Expanded(
            child: events.when(
              loading: () => const Center(child: BrandLoader()),
              error: (_, _) => ErrorState(
                what: 'the calendar',
                onRetry: () => ref.invalidate(calendarEventsProvider(w)),
              ),
              data: (list) {
                final byDay = <DateTime, List<CalendarEvent>>{};
                for (final e in list) {
                  (byDay[e.date] ??= []).add(e);
                }
                return switch (_view) {
                  _View.month => _MonthView(
                    focus: _focus,
                    selected: _selected,
                    byDay: byDay,
                    weekStart: _weekStart,
                    onSelect: (d) {
                      setState(() => _selected = d);
                      _showDay(context, d, byDay[d] ?? const []);
                    },
                  ),
                  _View.week => _WeekView(
                    from: w.from,
                    selected: _selected,
                    byDay: byDay,
                    onSelect: (d) => setState(() => _selected = d),
                  ),
                  _View.agenda => _Agenda(byDay: byDay),
                };
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showDay(
    BuildContext context,
    DateTime day,
    List<CalendarEvent> events,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DaySheet(day: day, events: events),
    );
  }
}

class _MonthView extends StatelessWidget {
  const _MonthView({
    required this.focus,
    required this.selected,
    required this.byDay,
    required this.weekStart,
    required this.onSelect,
  });
  final DateTime focus;
  final DateTime selected;
  final Map<DateTime, List<CalendarEvent>> byDay;
  final int weekStart;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(focus.year, focus.month, 1);
    final lead = (first.weekday - weekStart + 7) % 7;
    final days = DateTime(focus.year, focus.month + 1, 0).day;
    final cells = lead + days;
    final rows = (cells / 7).ceil();
    final p = context.palette;
    final today = startOfDay(DateTime.now());
    final names = [
      for (var i = 0; i < 7; i++)
        DateFormat.E().format(DateTime(2024, 1, 1 + ((weekStart - 1 + i) % 7))),
    ];
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            for (final n in names)
              Expanded(
                child: Center(
                  child: Text(n, style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final idx = r * 7 + c - lead;
                      if (idx < 0 || idx >= days) {
                        return const SizedBox(height: 56);
                      }
                      final d = DateTime(focus.year, focus.month, idx + 1);
                      final ev = byDay[d] ?? const [];
                      final isSel = d == selected;
                      final kinds = ev
                          .map((e) => e.kind)
                          .toSet()
                          .take(4)
                          .toList();
                      return Semantics(
                        button: true,
                        label:
                            '${AppDates.longMonthDay().format(d)}, ${ev.length} item(s)',
                        child: GestureDetector(
                          onTap: () => onSelect(d),
                          child: AnimatedContainer(
                            duration: Motion.d(context, Motion.small),
                            height: 56,
                            margin: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadii.sm),
                              color: isSel
                                  ? AppColors.primaryBlue.withValues(
                                      alpha: 0.28,
                                    )
                                  : null,
                              border: d == today
                                  ? Border.all(color: AppColors.cyan)
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${d.day}',
                                  style: TextStyle(color: p.textPrimary),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (final k in kinds)
                                      Container(
                                        width: 6,
                                        height: 6,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: kindColor(k),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: 4,
          children: [
            for (final k in CalendarKind.values)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(radius: 4, backgroundColor: kindColor(k)),
                  const SizedBox(width: 4),
                  Text(k.label, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _WeekView extends StatelessWidget {
  const _WeekView({
    required this.from,
    required this.selected,
    required this.byDay,
    required this.onSelect,
  });
  final DateTime from;
  final DateTime selected;
  final Map<DateTime, List<CalendarEvent>> byDay;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final days = [
      for (var i = 0; i < 7; i++) DateTime(from.year, from.month, from.day + i),
    ];
    final sel = days.contains(selected) ? selected : days.first;
    return Column(
      children: [
        Row(
          children: [
            for (final d in days)
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelect(d),
                  child: AnimatedContainer(
                    duration: Motion.d(context, Motion.small),
                    margin: const EdgeInsets.all(3),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                      color: d == sel
                          ? AppColors.primaryBlue.withValues(alpha: 0.28)
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          DateFormat.E().format(d),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text('${d.day}'),
                        Text(
                          '${(byDay[d] ?? const []).length}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        Expanded(child: _EventList(events: byDay[sel] ?? const [])),
      ],
    );
  }
}

class _Agenda extends StatelessWidget {
  const _Agenda({required this.byDay});
  final Map<DateTime, List<CalendarEvent>> byDay;

  @override
  Widget build(BuildContext context) {
    final days = byDay.keys.toList()..sort();
    if (days.isEmpty) {
      return const Center(child: Text('Nothing scheduled this month.'));
    }
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        for (final d in days) ...[
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md, bottom: 4),
            child: Text(
              AppDates.weekdayMonthDay().format(d),
              style: t.titleMedium,
            ),
          ),
          _EventList(events: byDay[d]!, shrink: true),
        ],
      ],
    );
  }
}

class _EventList extends ConsumerWidget {
  const _EventList({required this.events, this.shrink = false});
  final List<CalendarEvent> events;
  final bool shrink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideBalancesProvider);
    final primary = ref.watch(primaryCurrencyProvider);
    if (events.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Center(child: Text('Nothing on this day.')),
      );
    }
    return ListView(
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      padding: shrink ? EdgeInsets.zero : const EdgeInsets.all(AppSpacing.lg),
      children: [
        for (final e in events)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 6,
              backgroundColor: kindColor(e.kind),
            ),
            title: Text(e.title),
            subtitle: Text(
              '${e.kind.label}${e.projected ? ' · scheduled' : ''}',
            ),
            trailing: e.amountMinor == null
                ? null
                : Text(
                    hidden
                        ? '••••'
                        : Money(
                            e.amountMinor!,
                            Currency.byCode(e.currencyCode ?? primary.code),
                          ).format(),
                  ),
            onTap: e.route == null ? null : () => context.push(e.route!),
          ),
      ],
    );
  }
}

class _DaySheet extends StatelessWidget {
  const _DaySheet({required this.day, required this.events});
  final DateTime day;
  final List<CalendarEvent> events;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scroll) => GlassCard(
        radius: AppRadii.lg,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                AppDates.longDate().format(day),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Expanded(child: _EventList(events: events)),
          ],
        ),
      ),
    );
  }
}
