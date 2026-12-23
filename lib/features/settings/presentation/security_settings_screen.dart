import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/route_names.dart';
import '../../../app/theme/app_tokens.dart';
import '../../authentication/application/session_controller.dart';
import '../application/privacy_controller.dart';
import '../application/screen_protection.dart';

const _intervals = {
  0: 'Immediately',
  60: 'After 1 minute',
  300: 'After 5 minutes',
  900: 'After 15 minutes',
};

class SecuritySettingsScreen extends ConsumerWidget {
  const SecuritySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final c = ref.read(sessionProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Security')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          SwitchListTile(
            title: const Text('Hide balances'),
            subtitle: const Text('Mask amounts on the dashboard and lists'),
            value: ref.watch(hideBalancesProvider),
            onChanged: (v) => ref.read(hideBalancesProvider.notifier).set(v),
          ),
          if (ref.watch(screenProtectionGatewayProvider).supported)
            SwitchListTile(
              title: const Text('Hide in screenshots and app switcher'),
              subtitle: const Text(
                'Blocks screenshots, screen recording and the recent-apps preview',
              ),
              value: ref.watch(screenProtectionProvider),
              onChanged: (v) =>
                  ref.read(screenProtectionProvider.notifier).set(v),
            ),
          SwitchListTile(
            title: const Text('App lock'),
            subtitle: const Text('Require a PIN to open Expenso'),
            value: s.lockEnabled,
            onChanged: (on) async {
              if (on) {
                unawaited(context.push(RouteNames.pinSetup));
              } else {
                await c.disableLock();
              }
            },
          ),
          if (s.lockEnabled) ...[
            ListTile(
              title: const Text('Change PIN'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(RouteNames.pinSetup),
            ),
            SwitchListTile(
              title: const Text('Unlock with biometrics'),
              subtitle: const Text('The PIN always remains as a fallback'),
              value: s.biometricsEnabled,
              onChanged: (on) async {
                if (!on) return c.setBiometrics(false);
                final bio = ref.read(biometricServiceProvider);
                if (!await bio.isAvailable()) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Biometrics are not available or not enrolled on this device.',
                        ),
                      ),
                    );
                  }
                  return;
                }
                if (await bio.authenticate('Enable biometric unlock')) {
                  await c.setBiometrics(true);
                }
              },
            ),
            ListTile(
              title: const Text('Auto-lock'),
              trailing: DropdownButton<int>(
                value: _intervals.containsKey(s.autoLockSeconds)
                    ? s.autoLockSeconds
                    : 60,
                onChanged: (v) => c.setAutoLockSeconds(v!),
                items: [
                  for (final e in _intervals.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
