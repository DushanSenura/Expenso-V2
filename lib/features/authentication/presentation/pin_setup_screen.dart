import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/route_names.dart';
import '../../../app/theme/app_tokens.dart';
import '../application/session_controller.dart';
import '../domain/pin_service.dart';
import 'pin_entry.dart';

/// Create + confirm a PIN. When [fromOnboarding] this is the one-time "activate
/// your PIN" step after the first sign-in (it can be skipped); otherwise it
/// pops back to settings.
class PinSetupScreen extends ConsumerStatefulWidget {
  const PinSetupScreen({super.key, this.fromOnboarding = false});
  final bool fromOnboarding;
  @override
  ConsumerState<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends ConsumerState<PinSetupScreen> {
  String? _first;
  String? _error;

  Future<void> _finish() async {
    final session = ref.read(sessionProvider.notifier);
    if (widget.fromOnboarding) {
      await session.finishPinPrompt();
      // /pin-setup is also a settings route, so the launch redirect leaves it
      // alone; move to Home explicitly.
      if (mounted) context.go(RouteNames.home);
    } else if (mounted) {
      context.pop();
    }
  }

  Future<void> _onPin(String pin) async {
    if (_first == null) {
      setState(() {
        _first = pin;
        _error = null;
      });
      return;
    }
    if (pin != _first) {
      setState(() {
        _first = null;
        _error = 'PINs did not match. Start again.';
      });
      return;
    }
    await ref.read(pinServiceProvider).setPin(pin);
    await ref.read(sessionProvider.notifier).enableLock();
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.fromOnboarding,
        actions: [
          if (widget.fromOnboarding)
            TextButton(onPressed: _finish, child: const Text('Not now')),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _first == null
                        ? (widget.fromOnboarding
                              ? 'Activate your PIN'
                              : 'Create a PIN')
                        : 'Confirm your PIN',
                    style: t.headlineMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error ??
                        'Choose a ${PinService.pinLength}-digit PIN to lock Expenso.',
                    style: t.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  PinEntry(onComplete: _onPin),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
