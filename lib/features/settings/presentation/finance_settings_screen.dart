import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../accounts/data/account_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../application/finance_settings.dart';
import '../../../design_system/components/brand_loader.dart';

class FinanceSettingsScreen extends ConsumerWidget {
  const FinanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final defaultId = ref.watch(defaultAccountIdProvider);
    final t = Theme.of(context).textTheme;

    Future<void> saveProfile({String? currency, int? weekStart}) async {
      final p = profile;
      if (p == null) return;
      await ref
          .read(profileRepositoryProvider)
          .save(
            name: p.name,
            email: p.email,
            avatarPath: p.avatarPath,
            country: p.country,
            currencyCode: currency ?? p.currencyCode,
            weekStartDay: weekStart ?? p.weekStartDay,
          );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Finance settings')),
      body: profile == null
          ? const Center(child: BrandLoader())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: profile.currencyCode,
                  decoration: const InputDecoration(
                    labelText: 'Primary currency',
                    helperText:
                        'Used for totals, budgets and reports. Existing accounts keep their own currency; amounts in other currencies are never added in without conversion.',
                    helperMaxLines: 4,
                  ),
                  items: [
                    for (final c in Currency.supported)
                      DropdownMenuItem(value: c.code, child: Text(c.code)),
                  ],
                  onChanged: (v) => saveProfile(currency: v),
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: profile.weekStartDay,
                  decoration: const InputDecoration(
                    labelText: 'Week starts on',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: DateTime.monday,
                      child: Text('Monday'),
                    ),
                    DropdownMenuItem(
                      value: DateTime.sunday,
                      child: Text('Sunday'),
                    ),
                    DropdownMenuItem(
                      value: DateTime.saturday,
                      child: Text('Saturday'),
                    ),
                  ],
                  onChanged: (v) => saveProfile(weekStart: v),
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: accounts.any((a) => a.account.id == defaultId)
                      ? defaultId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Default account',
                    helperText: 'Pre-selected when you add a transaction.',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('First account'),
                    ),
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.account.id,
                        child: Text(a.account.name),
                      ),
                  ],
                  onChanged: (v) =>
                      ref.read(defaultAccountIdProvider.notifier).set(v),
                ),
                const SizedBox(height: AppSpacing.lg),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Budget status thresholds'),
                  subtitle: Text(
                    'When a budget turns Caution and Critical.',
                    style: t.bodySmall,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/budgets'),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Dates use your device’s regional format. Amounts use the grouping and decimals of each currency.',
                  style: t.bodySmall,
                ),
              ],
            ),
    );
  }
}
