import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/route_names.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../app/theme/theme_controller.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../authentication/application/session_controller.dart';
import '../../settings/application/accessibility_controller.dart';

class _Link {
  const _Link(this.label, this.icon, this.route);
  final String label;
  final IconData icon;
  final String route;
}

const _links = [
  _Link('Profile', Icons.person_outline, '/settings/profile'),
  _Link('Accounts', Icons.account_balance_wallet_outlined, '/accounts'),
  _Link('Reports & insights', Icons.insights_outlined, '/reports'),
  _Link('Subscriptions', Icons.subscriptions_outlined, '/subscriptions'),
  _Link('Bills', Icons.receipt_long_outlined, '/bills'),
  _Link('Recurring transactions', Icons.autorenew, '/recurring'),
  _Link('Fixed deposits', Icons.savings_outlined, '/fixed-deposits'),
  _Link('Money calendar', Icons.calendar_month_outlined, '/calendar'),
  _Link('Categories', Icons.category_outlined, '/categories'),
  _Link('Notifications', Icons.notifications_none, '/notifications'),
  _Link('Export (PDF / CSV)', Icons.ios_share_outlined, '/export'),
  _Link('Backup & restore', Icons.backup_outlined, '/backup'),
  _Link('Finance settings', Icons.tune, '/settings/finance'),
  _Link('Security', Icons.lock_outline, RouteNames.security),
  _Link('About', Icons.info_outline, '/about'),
];

/// Logging out returns to the email + password sign-in page. Nothing is
/// erased; the data stays on this device. A profile that never got a password
/// (created before sign-in existed) cannot sign back in, so it is sent to
/// Profile to add one instead.
Future<void> _logOut(BuildContext context, WidgetRef ref) async {
  final hasCreds = await ref.read(credentialServiceProvider).hasCredentials();
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => GlassAlertDialog(
      title: Text(hasCreds ? 'Log out?' : 'Set a password first'),
      content: Text(
        hasCreds
            ? 'You will need your email and password to sign in again. Your data stays on this device.'
            : 'This profile has no password yet, so you could not sign back in. Add one in Profile, then log out.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(hasCreds ? 'Log out' : 'Open Profile'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  if (hasCreds) {
    await ref.read(sessionProvider.notifier).signOut();
  } else {
    context.push('/settings/profile');
  }
}

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final mode = ref.watch(themeModeProvider);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          120,
        ),
        children: [
          Text('More', style: t.headlineMedium),
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance', style: t.titleMedium),
                const SizedBox(height: AppSpacing.md),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) =>
                      ref.read(themeModeProvider.notifier).setMode(s.first),
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reduce motion'),
                  subtitle: const Text(
                    'Turns off non-essential animation. Also follows your device setting.',
                  ),
                  value: ref.watch(accessibilityProvider).reduceMotion,
                  onChanged: ref
                      .read(accessibilityProvider.notifier)
                      .setReduceMotion,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reduce transparency'),
                  subtitle: const Text(
                    'Uses solid surfaces instead of blurred glass. Easier to read and lighter on older devices.',
                  ),
                  value: ref.watch(accessibilityProvider).reduceTransparency,
                  onChanged: ref
                      .read(accessibilityProvider.notifier)
                      .setReduceTransparency,
                ),
              ],
            ),
          ),
          for (final l in _links) ...[
            const SizedBox(height: AppSpacing.lg),
            ClayCard(
              onTap: () => context.push(l.route),
              semanticLabel: l.label,
              child: Row(
                children: [
                  Icon(l.icon),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: Text(l.label, style: t.titleMedium)),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            onTap: () => _logOut(context, ref),
            semanticLabel: 'Log out',
            child: Row(
              children: [
                const Icon(Icons.logout, color: AppColors.expense),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Log out',
                    style: t.titleMedium?.copyWith(color: AppColors.expense),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Text(
              'Expenso V2 · Developed by NovaCore Techs',
              style: t.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
