import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_tokens.dart';
import '../application/dashboard_providers.dart';
import '../domain/dashboard_layout.dart';

class CustomizeDashboardScreen extends ConsumerWidget {
  const CustomizeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(dashboardLayoutProvider);
    final c = ref.read(dashboardLayoutProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customize dashboard'),
        actions: [TextButton(onPressed: c.reset, child: const Text('Reset'))],
      ),
      body: Column(
        children: [
          SwitchListTile(
            title: const Text('Compact layout'),
            subtitle: const Text('Smaller charts and fewer rows'),
            value: layout.compact,
            onChanged: c.setCompact,
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              'Drag to reorder. Use the switch to show or hide a section.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: ReorderableListView(
              onReorderItem: c.reorder,
              children: [
                for (final s in layout.sections)
                  SwitchListTile(
                    key: ValueKey(s.id),
                    secondary: const Icon(Icons.drag_handle),
                    title: Text(DashboardSection.titles[s.id] ?? s.id),
                    value: s.visible,
                    onChanged: (v) => c.setVisible(s.id, v),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
