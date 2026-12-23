import 'package:flutter/material.dart';

import '../../../core/utils/app_dates.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../app/theme/theme_controller.dart';
import '../../../core/services/file_io.dart';
import '../../authentication/application/session_controller.dart';
import '../../budgets/data/budget_repository.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../notifications/application/notification_settings.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/backup_service.dart';
import 'data_health_card.dart';

const _tableLabels = {
  'accounts': 'Accounts',
  'transactions': 'Transactions',
  'categories': 'Categories',
  'budget_plans': 'Budgets',
  'savings_goals': 'Savings goals',
  'bills': 'Bills',
  'subscriptions': 'Subscriptions',
  'recurring_rules': 'Recurring rules',
  'fixed_deposits': 'Fixed deposits',
};

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Prompts for text; returns null when cancelled.
  Future<String?> _ask(
    String title,
    String label, {
    bool obscure = false,
    String? helper,
    String confirm = 'OK',
  }) async {
    final ctl = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctl,
          obscureText: obscure,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            helperText: helper,
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, ctl.text),
            child: Text(confirm),
          ),
        ],
      ),
    );
    disposeAfterDialog([ctl]);
    return r;
  }

  Future<void> _create() async {
    final encrypt = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Create backup'),
        content: const Text(
          'A backup file holds all your financial data and receipts. Encrypt it with a password '
          'so it is safe to store in cloud drives or email. There is no way to recover a lost '
          'backup password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('No encryption'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Encrypt'),
          ),
        ],
      ),
    );
    if (encrypt == null) return;
    if (!encrypt) {
      if (!mounted) return;
      final sure = await showDialog<bool>(
        context: context,
        builder: (c) => GlassAlertDialog(
          title: const Text('Create an unencrypted backup?'),
          content: const Text(
            'Anyone who gets this file can read all your accounts, transactions '
            'and receipts. Only continue if you will keep it somewhere private.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Create unencrypted'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    String? password;
    if (encrypt) {
      password = await _ask(
        'Backup password',
        'Password',
        obscure: true,
        helper: 'At least 8 characters.',
        confirm: 'Next',
      );
      if (password == null) return;
      if (password.length < 8) return _snack('Use at least 8 characters.');
      final again = await _ask(
        'Confirm password',
        'Repeat password',
        obscure: true,
        confirm: 'Create',
      );
      if (again == null) return;
      if (again != password) return _snack('The passwords did not match.');
    }
    setState(() => _busy = true);
    try {
      final svc = await ref.read(backupServiceProvider.future);
      final bytes = await svc.createBackup(password: password);
      final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
      final saved = await saveBytesAs(
        fileName: 'expenso-backup-$stamp.expenso',
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: 'Save backup',
      );
      if (saved) await svc.logBackupSaved(encrypted: password != null);
      if (mounted) {
        _snack(
          saved
              ? 'Backup saved (${(bytes.length / 1024).round()} KB).'
              : 'Backup cancelled.',
        );
      }
    } catch (e) {
      if (mounted) _snack('Could not create the backup.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final picked = await pickFileBytes(dialogTitle: 'Choose a backup file');
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final svc = await ref.read(backupServiceProvider.future);
      String? password;
      if (svc.isEncrypted(picked.bytes)) {
        setState(() => _busy = false);
        password = await _ask(
          'Backup password',
          'Password',
          obscure: true,
          confirm: 'Open',
        );
        if (password == null) return;
        setState(() => _busy = true);
      }
      final preview = await svc.inspect(picked.bytes, password: password);
      setState(() => _busy = false);
      if (!mounted) return;
      final ok = await _confirmRestore(preview);
      if (ok != true) return;
      setState(() => _busy = true);
      final result = await svc.restore(preview);
      _refreshAfterDataChange();
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => GlassAlertDialog(
            title: const Text('Restore complete'),
            content: Text(
              'Restored ${result.rows} records and ${result.receipts} receipt(s). '
              'The data was checked after restoring and matches the backup.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    } on BackupException catch (e) {
      if (mounted) _snack(e.message);
    } catch (_) {
      if (mounted) _snack('Could not restore that file.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmRestore(BackupPreview p) {
    final df = AppDates.date().add_jm();
    return showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Restore this backup?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Created ${df.format(p.createdAt)}${p.wasEncrypted ? ' · encrypted' : ''}',
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final e in _tableLabels.entries)
                if ((p.tableCounts[e.key] ?? 0) > 0)
                  Text('${e.value}: ${p.tableCounts[e.key]}'),
              if (p.receiptCount > 0) Text('Receipts: ${p.receiptCount}'),
              const SizedBox(height: AppSpacing.md),
              Text(
                'This REPLACES everything currently in Expenso with the contents of this backup. '
                'Create a backup of your current data first if you may need it.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Replace my data'),
          ),
        ],
      ),
    );
  }

  /// Providers that cache values read from preferences must re-read them.
  void _refreshAfterDataChange() {
    for (final p in [
      sessionProvider,
      themeModeProvider,
      hideBalancesProvider,
      dashboardLayoutProvider,
      budgetThresholdsProvider,
      notificationSettingsProvider,
    ]) {
      ref.invalidate(p);
    }
  }

  Future<void> _clear() async {
    final typed = await _ask(
      'Clear all financial data',
      'Type DELETE to confirm',
      helper:
          'This permanently deletes accounts, transactions, budgets, goals, bills, subscriptions, '
          'deposits and receipts on this device. Your profile and app lock stay. This cannot be undone.',
      confirm: 'Delete',
    );
    if (typed == null) return;
    if (typed.trim() != 'DELETE') return _snack('Nothing was deleted.');
    setState(() => _busy = true);
    try {
      final svc = await ref.read(backupServiceProvider.future);
      await svc.clearFinancialData();
      _snack('All financial data was cleared.');
    } catch (_) {
      _snack('Could not clear the data.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Your data lives only on this device. A backup lets you move it or recover it.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Create backup'),
              onPressed: _create,
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              icon: const Icon(Icons.restore),
              label: const Text('Restore from backup'),
              onPressed: _restore,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Included: accounts, transactions, categories, budgets, goals and savings rules, bills, '
              'subscriptions, recurring rules, fixed deposits, notifications, receipt images and your '
              'display and notification preferences.\n\n'
              'Never included: your app-lock PIN and biometric settings. Set the lock up again after '
              'restoring on a new device.\n\n'
              'Restoring checks the file first, replaces data in one step (all or nothing), then verifies '
              'the result.',
              style: t.bodySmall,
            ),
            const SizedBox(height: AppSpacing.xl),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
            const DataHealthCard(),
            const SizedBox(height: AppSpacing.xl),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Danger zone',
              style: t.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Clear all financial data'),
              onPressed: _clear,
            ),
          ],
        ),
      ),
    );
  }
}
