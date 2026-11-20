import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../profile/data/profile_repository.dart';
import '../application/session_controller.dart';
import '../domain/credential_service.dart';
import '../domain/pin_service.dart';

/// Email + password sign-in. Shown the first time after the profile is
/// created, and again after logging out. The credentials are checked on this
/// device against the salted hash stored at profile setup.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  /// null while checking; false for a profile that predates sign-in and has
  /// no email + password yet (the screen then creates them).
  bool? _hasCreds;
  bool _prefilled = false;
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(credentialServiceProvider).hasCredentials().then((v) {
      if (mounted) setState(() => _hasCreds = v);
    });
  }

  @override
  void dispose() {
    _confirm.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email.');
      return;
    }
    if (_password.text.length < CredentialService.minPasswordLength) {
      setState(
        () => _error =
            'Use at least ${CredentialService.minPasswordLength} characters for the password.',
      );
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref.read(credentialServiceProvider).set(email, _password.text);
    if (!mounted) return;
    await ref.read(sessionProvider.notifier).signIn();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_hasCreds == false) return _create();
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await ref
        .read(credentialServiceProvider)
        .verify(_email.text, _password.text);
    if (!mounted) return;
    switch (r.result) {
      case PinResult.ok:
        await ref.read(sessionProvider.notifier).signIn();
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

  Future<void> _erase() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Reset Expenso?'),
        content: const Text(
          'Expenso keeps everything on this device and cannot recover a '
          'forgotten password. Resetting permanently erases ALL local '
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
    final hasCreds = _hasCreds;
    if (hasCreds == null) {
      return const Scaffold(body: Center(child: BrandLoader()));
    }
    if (!hasCreds && !_prefilled) {
      _prefilled = true;
      _email.text = ref.watch(profileProvider).value?.email ?? '';
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(AppSpacing.xl),
              children: [
                Text(
                  hasCreds ? 'Sign in' : 'Create your sign-in',
                  style: t.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  hasCreds
                      ? 'Use the email and password you chose when you created your profile.'
                      : 'Choose an email and password. You will use them to sign in and to reset a forgotten PIN.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xl),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: AppSpacing.md),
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
                if (!hasCreds) ...[
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _confirm,
                    obscureText: !_show,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      labelText: 'Confirm password',
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const BrandLoader(size: 8, label: 'Signing in')
                      : Text(hasCreds ? 'Sign in' : 'Create sign-in'),
                ),
                if (hasCreds) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: _busy ? null : _erase,
                    child: const Text('Forgot password? Reset Expenso'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
