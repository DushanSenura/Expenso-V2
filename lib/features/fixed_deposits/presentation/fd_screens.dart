import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/money_text.dart';
import '../../profile/data/primary_currency.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/fd_repository.dart';
import '../domain/fd_calculator.dart';
import '../../../design_system/components/brand_loader.dart';

const _estimateNote =
    'Estimated from the rate you entered. Banks use their own day-count and '
    'rounding rules, so this is not a guaranteed quotation.';

InterestMethod _method(FixedDeposit f) =>
    f.method == 'compound' ? InterestMethod.compound : InterestMethod.simple;

FdQuote _quote(FixedDeposit f) => quoteFor(
  principalMinor: f.principalMinor,
  rateBp: f.rateBp,
  start: f.startDate,
  end: f.maturityDate,
  method: _method(f),
  compounding: Compounding.parse(f.compounding),
);

class FixedDepositsScreen extends ConsumerWidget {
  const FixedDepositsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(fixedDepositsProvider);
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fixed deposits'),
        actions: [
          IconButton(
            tooltip: 'Interest calculator',
            icon: const Icon(Icons.calculate_outlined),
            onPressed: () => context.push('/fixed-deposits/calculator'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/fixed-deposits/new'),
        icon: const Icon(Icons.add),
        label: const Text('Add deposit'),
      ),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'deposits',
          onRetry: () => ref.invalidate(fixedDepositsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.savings_outlined,
              title: 'No fixed deposits',
              message:
                  'Record a deposit to track its maturity and estimated return.',
            );
          }
          final live = list
              .where((f) => f.status == 'active' && f.currencyCode == cur.code)
              .toList();
          final principal = live.fold<int>(0, (a, f) => a + f.principalMinor);
          final estMaturity = live.fold<int>(
            0,
            (a, f) => a + _quote(f).maturity,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              100,
            ),
            children: [
              ClayCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Active portfolio (${cur.code})', style: t.bodySmall),
                    MoneyText(
                      Money(principal, cur),
                      hidden: hidden,
                      style: t.headlineMedium,
                    ),
                    Text(
                      '${live.length} deposit(s) · estimated at maturity ${hidden ? '••••' : Money(estMaturity, cur).format()}',
                      style: t.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(_estimateNote, style: t.bodySmall),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              for (final f in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: ClayCard(
                    onTap: () => context.push('/fixed-deposits/${f.id}'),
                    semanticLabel: f.institution,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_balance,
                          color: AppColors.cyan,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(f.institution, style: t.titleMedium),
                              Text(() {
                                final p = phaseOf(
                                  status: f.status,
                                  maturity: f.maturityDate,
                                  now: now,
                                );
                                final d = daysBetween(now, f.maturityDate);
                                return switch (p) {
                                  FdPhase.closed => 'Closed',
                                  FdPhase.matured =>
                                    'Matured ${AppDates.date().format(f.maturityDate)}',
                                  FdPhase.active =>
                                    '${(f.rateBp / 100).toStringAsFixed(2)}% · $d day(s) to maturity',
                                };
                              }(), style: t.bodySmall),
                            ],
                          ),
                        ),
                        FlexibleMoney(
                          Money(
                            f.principalMinor,
                            Currency.byCode(f.currencyCode),
                          ),
                          hidden: hidden,
                          style: t.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class FixedDepositDetailScreen extends ConsumerWidget {
  const FixedDepositDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(fixedDepositProvider(id)).value;
    final hidden = ref.watch(hideBalancesProvider);
    if (f == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      );
    }
    final t = Theme.of(context).textTheme;
    final cur = Currency.byCode(f.currencyCode);
    final now = DateTime.now();
    final q = _quote(f);
    final phase = phaseOf(status: f.status, maturity: f.maturityDate, now: now);
    final accrued = accruedInterest(
      principalMinor: f.principalMinor,
      rateBp: f.rateBp,
      start: f.startDate,
      maturity: f.maturityDate,
      now: now,
      method: _method(f),
      compounding: Compounding.parse(f.compounding),
    );
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    final df = AppDates.date();
    final remaining = daysBetween(now, f.maturityDate);
    final total = (daysBetween(f.startDate, f.maturityDate)).clamp(1, 100000);
    final progress = (daysBetween(f.startDate, now) / total).clamp(0.0, 1.0);

    Widget row(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(a, style: t.bodySmall)),
          const SizedBox(width: 8),
          Flexible(child: Text(b, textAlign: TextAlign.end)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(f.institution),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/fixed-deposits/$id/edit'),
          ),
          IconButton(
            tooltip: f.status == 'closed' ? 'Reopen' : 'Mark as closed',
            icon: Icon(
              f.status == 'closed'
                  ? Icons.unarchive_outlined
                  : Icons.check_circle_outline,
            ),
            onPressed: () => ref
                .read(fdRepositoryProvider)
                .setClosed(id, f.status != 'closed'),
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
                Text(fmt(f.principalMinor), style: t.displayLarge),
                Text(switch (phase) {
                  FdPhase.active => '$remaining day(s) to maturity',
                  FdPhase.matured => 'Matured',
                  FdPhase.closed => 'Closed',
                }),
                const SizedBox(height: AppSpacing.md),
                if (phase == FdPhase.active)
                  LinearProgressIndicator(value: progress),
                const SizedBox(height: AppSpacing.md),
                row('Annual rate', '${(f.rateBp / 100).toStringAsFixed(2)}%'),
                row(
                  'Method',
                  f.method == 'compound'
                      ? 'Compound (${Compounding.parse(f.compounding).label.toLowerCase()})'
                      : 'Simple',
                ),
                row('Start', df.format(f.startDate)),
                row('Maturity', df.format(f.maturityDate)),
                if (f.referenceNo != null) row('Reference', f.referenceNo!),
                row('Reminder', '${f.reminderDays} day(s) before maturity'),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Estimated return', style: t.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                row('Interest earned so far', fmt(accrued)),
                row('Interest at maturity', fmt(q.interest)),
                row('Maturity amount', fmt(q.maturity)),
                const SizedBox(height: AppSpacing.sm),
                Text(_estimateNote, style: t.bodySmall),
              ],
            ),
          ),
          if (f.notes != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(f.notes!, style: t.bodySmall),
          ],
        ],
      ),
    );
  }
}

class FixedDepositFormScreen extends ConsumerStatefulWidget {
  const FixedDepositFormScreen({super.key, this.id});
  final String? id;
  @override
  ConsumerState<FixedDepositFormScreen> createState() => _FdFormState();
}

class _FdFormState extends ConsumerState<FixedDepositFormScreen> {
  final _inst = TextEditingController();
  final _ref = TextEditingController();
  final _principal = TextEditingController();
  final _rate = TextEditingController();
  final _reminder = TextEditingController(text: '7');
  final _notes = TextEditingController();
  InterestMethod _method = InterestMethod.simple;
  Compounding _comp = Compounding.annual;
  DateTime _start = DateTime.now();
  DateTime _maturity = DateTime.now().add(const Duration(days: 365));
  Currency? _currency;
  bool _loaded = false;
  String? _error;

  bool get _editing => widget.id != null;

  @override
  void dispose() {
    for (final c in [_inst, _ref, _principal, _rate, _reminder, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(Currency cur) async {
    try {
      final principal = Money.parse(_principal.text, cur).minorUnits;
      final rateText = _rate.text.trim().replaceAll(',', '');
      final rate = double.tryParse(rateText);
      if (rate == null) {
        throw const FinanceException('Enter the annual interest rate.');
      }
      final bp = (rate * 100).round();
      final repo = ref.read(fdRepositoryProvider);
      final reminder = int.tryParse(_reminder.text.trim()) ?? 7;
      if (_editing) {
        await repo.update(
          widget.id!,
          institution: _inst.text,
          referenceNo: _ref.text,
          principalMinor: principal,
          rateBp: bp,
          startDate: _start,
          maturityDate: _maturity,
          method: _method,
          compounding: _comp,
          reminderDays: reminder,
          notes: _notes.text,
        );
      } else {
        await repo.create(
          institution: _inst.text,
          referenceNo: _ref.text,
          principalMinor: principal,
          currencyCode: cur.code,
          rateBp: bp,
          startDate: _start,
          maturityDate: _maturity,
          method: _method,
          compounding: _comp,
          reminderDays: reminder,
          notes: _notes.text,
        );
      }
      if (mounted) context.pop();
    } on FinanceException catch (e) {
      setState(() => _error = e.message);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_editing && !_loaded) {
      final f = ref.watch(fixedDepositProvider(widget.id!)).value;
      if (f == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _loaded = true;
      _currency = Currency.byCode(f.currencyCode);
      _inst.text = f.institution;
      _ref.text = f.referenceNo ?? '';
      _principal.text = Money(f.principalMinor, _currency!).toDecimalString();
      _rate.text = (f.rateBp / 100).toString();
      _method = _method.name == f.method
          ? _method
          : (f.method == 'compound'
                ? InterestMethod.compound
                : InterestMethod.simple);
      _comp = Compounding.parse(f.compounding);
      _start = f.startDate;
      _maturity = f.maturityDate;
      _reminder.text = '${f.reminderDays}';
      _notes.text = f.notes ?? '';
    }
    final Currency cur = _currency ?? ref.watch(primaryCurrencyProvider);
    final df = AppDates.date();
    Future<DateTime?> pick(DateTime d) => showDatePicker(
      context: context,
      initialDate: d,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 30),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit deposit' : 'New fixed deposit'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            controller: _inst,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Bank / institution'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _ref,
            decoration: const InputDecoration(
              labelText: 'FD reference number (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_editing) ...[
            DropdownButtonFormField<Currency>(
              isExpanded: true,
              initialValue: cur,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                for (final c in Currency.supported)
                  DropdownMenuItem(value: c, child: Text(c.code)),
              ],
              onChanged: (v) => setState(() => _currency = v),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          TextField(
            controller: _principal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Principal (${cur.code})'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Annual interest rate (%)',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<InterestMethod>(
            segments: const [
              ButtonSegment(
                value: InterestMethod.simple,
                label: Text('Simple'),
              ),
              ButtonSegment(
                value: InterestMethod.compound,
                label: Text('Compound'),
              ),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          if (_method == InterestMethod.compound) ...[
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<Compounding>(
              isExpanded: true,
              initialValue: _comp,
              decoration: const InputDecoration(labelText: 'Compounded'),
              items: [
                for (final c in Compounding.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (v) => setState(() => _comp = v!),
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: const Text('Start date'),
            subtitle: Text(df.format(_start)),
            onTap: () async {
              final d = await pick(_start);
              if (d != null) setState(() => _start = d);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_available),
            title: const Text('Maturity date'),
            subtitle: Text(df.format(_maturity)),
            onTap: () async {
              final d = await pick(_maturity);
              if (d != null) setState(() => _maturity = d);
            },
          ),
          TextField(
            controller: _reminder,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Remind me this many days before maturity',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(onPressed: () => _save(cur), child: const Text('Save')),
        ],
      ),
    );
  }
}

/// Stand-alone what-if calculator; nothing is saved.
class FdCalculatorScreen extends ConsumerStatefulWidget {
  const FdCalculatorScreen({super.key});
  @override
  ConsumerState<FdCalculatorScreen> createState() => _FdCalcState();
}

class _FdCalcState extends ConsumerState<FdCalculatorScreen> {
  final _principal = TextEditingController(text: '100000');
  final _rate = TextEditingController(text: '8');
  final _months = TextEditingController(text: '12');
  InterestMethod _method = InterestMethod.simple;
  Compounding _comp = Compounding.annual;

  @override
  void dispose() {
    _principal.dispose();
    _rate.dispose();
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cur = ref.watch(primaryCurrencyProvider);
    final t = Theme.of(context).textTheme;
    FdQuote? quote;
    String? problem;
    try {
      final p = Money.parse(_principal.text, cur).minorUnits;
      final rate = double.tryParse(_rate.text.trim());
      final months = int.tryParse(_months.text.trim());
      if (rate == null || months == null || months < 1 || p <= 0) {
        problem = 'Enter a principal, a rate and a term in months.';
      } else {
        final start = DateTime.now();
        quote = quoteFor(
          principalMinor: p,
          rateBp: (rate * 100).round(),
          start: start,
          end: addMonths(start, months),
          method: _method,
          compounding: _comp,
        );
      }
    } on FormatException catch (e) {
      problem = e.message;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Interest calculator')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            controller: _principal,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Principal (${cur.code})'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _rate,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Annual rate (%)'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _months,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Term (months)'),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<InterestMethod>(
            segments: const [
              ButtonSegment(
                value: InterestMethod.simple,
                label: Text('Simple'),
              ),
              ButtonSegment(
                value: InterestMethod.compound,
                label: Text('Compound'),
              ),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          if (_method == InterestMethod.compound) ...[
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<Compounding>(
              isExpanded: true,
              initialValue: _comp,
              decoration: const InputDecoration(labelText: 'Compounded'),
              items: [
                for (final c in Compounding.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (v) => setState(() => _comp = v!),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: quote == null
                ? Text(problem ?? '', style: t.bodySmall)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Estimated interest', style: t.bodySmall),
                      Text(
                        Money(quote.interest, cur).format(),
                        style: t.headlineMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text('Maturity amount', style: t.bodySmall),
                      Text(
                        Money(quote.maturity, cur).format(),
                        style: t.headlineMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '${quote.days} days. $_estimateNote',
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
