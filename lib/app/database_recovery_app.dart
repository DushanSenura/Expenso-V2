import 'package:flutter/material.dart';

import '../core/database/database_connection.dart';

/// Shown instead of the app when the encrypted database cannot be opened
/// because its key is gone (for example secure storage was cleared). The data
/// in that file cannot be recovered; an encrypted backup can be restored after
/// starting fresh.
class DatabaseRecoveryApp extends StatefulWidget {
  const DatabaseRecoveryApp({super.key, required this.onRestart});

  /// Called after the unreadable database was removed; starts the app again.
  final Future<void> Function() onRestart;

  @override
  State<DatabaseRecoveryApp> createState() => _DatabaseRecoveryAppState();
}

class _DatabaseRecoveryAppState extends State<DatabaseRecoveryApp> {
  bool _busy = false;
  String? _error;

  Future<void> _startFresh(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Start fresh?'),
        content: const Text(
          'This permanently deletes the unreadable data on this device. '
          'You can then restore an encrypted backup from More > Backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete and start fresh'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await DatabaseSession.startFresh();
      await widget.onRestart();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not reset the data. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.lock_outline, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        'Your data cannot be opened',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Expenso keeps your data encrypted with a key stored '
                        'in this device\'s secure storage. That key is no '
                        'longer available (for example after the device '
                        'storage was cleared or the app was reinstalled), so '
                        'the data cannot be read.\n\n'
                        'If you have an encrypted backup, start fresh and '
                        'restore it from More > Backup.',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _busy ? null : () => _startFresh(context),
                        child: const Text('Start fresh'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
