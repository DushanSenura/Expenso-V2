import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../app/theme/app_tokens.dart';

final packageInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(packageInfoProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.lg),
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 96,
                height: 96,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.account_balance_wallet, size: 64),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Center(child: Text('Expenso V2', style: t.headlineMedium)),
          Center(
            child: Text('Developed by NovaCore Techs', style: t.bodySmall),
          ),
          Center(
            child: Text(
              info.when(
                data: (i) => 'Version ${i.version} (build ${i.buildNumber})',
                loading: () => 'Version …',
                error: (_, _) => 'Version unavailable',
              ),
              style: t.bodySmall,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Privacy', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Expenso keeps your financial data on this device. It has no account, no '
            'analytics and no cloud sync, and it makes no network requests of its own. '
            'Data leaves the device only when you export or back it up and choose where '
            'to save the file.\n\n'
            'The app lock PIN is stored only as a salted hash in your device’s secure '
            'storage. The PIN protects access to the app; it is not the encryption key. The '
            'database file is encrypted with a random key kept in your device’s secure '
            'storage; receipt photos are not encrypted, so keep your device’s screen lock '
            'on. Backups and exports you save are your responsibility: encrypt backups '
            'with a password.\n\n'
            'Expenso is a personal tracker. It is not a bank, does not move money, and its '
            'estimates, forecasts and health score are not financial advice.',
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            icon: const Icon(Icons.description_outlined),
            label: const Text('Open-source licences'),
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Expenso V2',
              applicationVersion: info.value?.version,
              applicationLegalese: '© NovaCore Techs',
            ),
          ),
        ],
      ),
    );
  }
}
