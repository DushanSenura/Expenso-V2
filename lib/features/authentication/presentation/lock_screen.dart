import 'dart:async';

import 'package:flutter/material.dart';

import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/route_names.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../design_system/components/brand_loader.dart';
import '../application/session_controller.dart';
import '../domain/credential_service.dart';
import '../domain/pin_service.dart';
import 'pin_entry.dart';

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});
  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _message;
  Timer? _ticker;
  Duration? _lockedFor;

  @override
  void initState() {
    super.initState();
    if (ref.read(sessionProvider).biometricsEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _biometric() async {
    final ok = await ref
        .read(biometricServiceProvider)
        .authenticate('Unlock Expenso');
    if (ok && mounted) ref.read(sessionProvider.notifier).unlock();
  }

  void _startCountdown(Duration d) {
    _ticker?.cancel();
    var left = d;
    setState(() => _lockedFor = left);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      left -= const Duration(seconds: 1);
      if (!mounted) return;
      if (left <= Duration.zero) {
        t.cancel();
        setState(() {
          _lockedFor = null;
          _message = null;
        });
      } else {
        setState(() => _lockedFor = left);
      }
    });
  }

  Future<void> _submit(String pin) async {
    final r = await ref.read(pinServiceProvider).verify(pin);
    if (!mounted) return;
    switch (r.result) {
      case PinResult.ok:
        ref.read(sessionProvider.notifier).unlock();
      case PinResult.wrong:
        setState(
          () => _message =
              'Incorrect PIN. ${r.attemptsLeft} attempt(s) before a temporary lock.',
        );
      case PinResult.lockedOut:
        unawaited(
          ref
              .read(appDatabaseProvider)
              .auditEvent('security', 'unlock_lockout'),
        );
        _startCountdown(r.retryAfter ?? const Duration(seconds: 30));
    }
  }

  Future<void> _forgot() async {
    final creds = ref.read(credentialServiceProvider);
    final hasCreds = await creds.hasCredentials();
    if (!mounted) return;
    if (!hasCreds) return _erase();
    final router = GoRouter.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RecoveryDialog(service: creds),
    );
    if (!mounted || ok == null) return;
    if (ok) {
      // Identity confirmed: drop the old PIN, open the app, then ask for a
      // new one straight away.
      await ref.read(sessionProvider.notifier).disableLock(viaRecovery: true);
      router.go(RouteNames.home);
      unawaited(router.push(RouteNames.pinSetup));
    } else {
      await _erase();
    }
  }

  Future<void> _erase() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Reset Expenso?'),
        content: const Text(
          'Expenso keeps everything on this device and cannot recover a '
          'forgotten PIN or password. Resetting permanently erases ALL local '
          'financial data and settings. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Erase everything'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(sessionProvider.notifier).eraseEverything();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final bio = ref.watch(sessionProvider).biometricsEnabled;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.lock_outline, size: 48),
                    const SizedBox(height: AppSpacing.md),
                    Text('Enter your PIN', style: t.headlineMedium),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _lockedFor != null
                          ? 'Too many attempts. Try again in ${_lockedFor!.inSeconds}s.'
                          : (_message ?? ' '),
                      style: t.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    PinEntry(onComplete: _submit, enabled: _lockedFor == null),
                    const SizedBox(height: AppSpacing.md),
                    if (bio)
                      TextButton.icon(
                        onPressed: _biometric,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Use biometrics'),
                      ),
                    TextButton(
                      onPressed: _forgot,
                      child: const Text('Forgot PIN?'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the email and password chosen at profile setup. Pops `true` when
/// they match, `false` when the user gives up and wants to erase instead, and
/// `null` when cancelled.
class _RecoveryDialog extends StatefulWidget {
  const _RecoveryDialog({required this.service});
  final CredentialService service;

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await widget.service.verify(_email.text, _password.text);
    if (!mounted) return;
    switch (r.result) {
      case PinResult.ok:
        Navigator.pop(context, true);
      case PinResult.wrong:
        setState(() {
          _busy = false;
          _error =
              'Email or password is incorrect. ${r.attemptsLeft} attempt(s) before a temporary lock.';
        });
      case PinResult.lockedOut:
        setState(() {
          _busy = false;
          _error =
              'Too many attempts. Try again in ${(r.retryAfter ?? const Duration(seconds: 30)).inSeconds}s.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassAlertDialog(
      title: const Text('Reset your PIN'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Enter the email and password you chose when you created your profile.',
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _password,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide password' : 'Show password',
                  icon: Icon(
                    _show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: AppSpacing.md),
              const BrandLoader(size: 10, label: 'Checking'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Erase instead'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: const Text('Reset PIN'),
        ),
      ],
    );
  }
}
