import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/database/integrity.dart';
import '../../../core/utils/app_dates.dart';

/// "Check data health": runs the database checks on demand and offers the
/// safe repairs. Shows counts only, never record contents.
class DataHealthCard extends ConsumerStatefulWidget {
  const DataHealthCard({super.key});
  @override
  ConsumerState<DataHealthCard> createState() => _DataHealthCardState();
}

class _DataHealthCardState extends ConsumerState<DataHealthCard> {
  IntegrityReport? _report;
  bool _busy = false;
  String? _failed;
  String? _note;

  Future<void> _run({String? note}) async {
    setState(() {
      _busy = true;
      _failed = null;
      _note = note;
    });
    try {
      final r = await ref.read(databaseIntegrityProvider).check();
      if (mounted) setState(() => _report = r);
    } catch (_) {
      if (mounted) {
        setState(() => _failed = 'The check could not be completed.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _repair() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Repair data?'),
        content: const Text(
          'This applies only the safe fixes listed as repairable. Back up '
          'first if you want to be able to undo it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Repair'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final n = await ref.read(databaseIntegrityProvider).repair();
      await _run(note: 'Repaired $n record${n == 1 ? '' : 's'}.');
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = 'The repair could not be completed. Nothing was changed.';
        });
      }
    }
  }

  IconData _icon(IssueSeverity s) => switch (s) {
    IssueSeverity.critical => Icons.error_outline,
    IssueSeverity.warning => Icons.warning_amber_rounded,
    IssueSeverity.info => Icons.info_outline,
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Data health', style: t.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Checks the database for damage and records that no longer match '
          'each other. Nothing is changed unless you choose Repair.',
          style: t.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          icon: const Icon(Icons.health_and_safety_outlined),
          label: const Text('Check data health'),
          onPressed: _busy ? null : _run,
        ),
        if (_busy) ...[
          const SizedBox(height: AppSpacing.sm),
          const LinearProgressIndicator(),
        ],
        if (_failed != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_failed!, style: t.bodySmall),
        ],
        if (_note != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_note!, style: t.bodySmall),
        ],
        if (r != null) ...[
          const SizedBox(height: AppSpacing.md),
          if (r.healthy)
            Row(
              children: [
                const Icon(Icons.check_circle_outline),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'No problems found · checked '
                    '${AppDates.date().add_jm().format(r.checkedAt)}',
                    style: t.bodyMedium,
                  ),
                ),
              ],
            )
          else ...[
            for (final i in r.issues)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(_icon(i.severity)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${i.title} (${i.count})', style: t.bodyMedium),
                          if (i.advice.isNotEmpty)
                            Text(i.advice, style: t.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (r.canRepair)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.build_outlined),
                label: const Text('Repair what can be repaired'),
                onPressed: _busy ? null : _repair,
              ),
          ],
        ],
      ],
    );
  }
}
