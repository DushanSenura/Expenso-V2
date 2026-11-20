import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/glass/glass_navigation.dart';
import 'quick_actions_sheet.dart';

const _destinations = [
  NavDestination('Home', Icons.home_outlined, Icons.home_rounded),
  NavDestination(
    'Transactions',
    Icons.receipt_long_outlined,
    Icons.receipt_long,
  ),
  NavDestination('Budgets', Icons.pie_chart_outline, Icons.pie_chart),
  NavDestination('Goals', Icons.flag_outlined, Icons.flag),
  NavDestination('More', Icons.grid_view_outlined, Icons.grid_view_rounded),
];

/// Width classes. Phones get the floating glass bar; tablets a compact
/// rail; desktops an extended sidebar.
enum ShellSize { compact, medium, expanded }

ShellSize shellSizeFor(double width) => width >= 1100
    ? ShellSize.expanded
    : width >= 720
    ? ShellSize.medium
    : ShellSize.compact;

/// Adaptive shell: glass bottom bar + central quick-action button on phones,
/// navigation rail on tablets, sidebar on desktop. Desktop keyboard
/// shortcuts: Ctrl/Cmd+1-5 switch tabs, +N new transaction, +F search,
/// +Shift+N quick actions.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int i) =>
      shell.goBranch(i, initialLocation: i == shell.currentIndex);

  Map<ShortcutActivator, VoidCallback> _shortcuts(BuildContext context) {
    final keys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
    ];
    final map = <ShortcutActivator, VoidCallback>{};
    for (final mod in [
      (control: true, meta: false),
      (control: false, meta: true),
    ]) {
      for (var i = 0; i < keys.length; i++) {
        map[SingleActivator(
          keys[i],
          control: mod.control,
          meta: mod.meta,
        )] = () =>
            _go(i);
      }
      map[SingleActivator(
        LogicalKeyboardKey.keyN,
        control: mod.control,
        meta: mod.meta,
      )] = () =>
          context.push('/transactions/new');
      map[SingleActivator(
        LogicalKeyboardKey.keyN,
        control: mod.control,
        meta: mod.meta,
        shift: true,
      )] = () =>
          showQuickActions(context);
      map[SingleActivator(
        LogicalKeyboardKey.keyF,
        control: mod.control,
        meta: mod.meta,
      )] = () =>
          _go(1);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final size = shellSizeFor(MediaQuery.sizeOf(context).width);
    // Home has its own "More" button for the same menu, and More has no add flow.
    final showFab = shell.currentIndex != 0 && shell.currentIndex != 4;
    Widget body;

    if (size == ShellSize.compact) {
      body = Scaffold(
        extendBody: true,
        body: shell,
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        floatingActionButton: showFab
            ? Padding(
                padding: const EdgeInsets.only(bottom: 74),
                child: FloatingActionButton(
                  tooltip: 'Quick actions',
                  backgroundColor: AppColors.primaryBlue,
                  foregroundColor: Colors.white,
                  onPressed: () => showQuickActions(context),
                  child: const Icon(Icons.add),
                ),
              )
            : null,
        bottomNavigationBar: RepaintBoundary(
          child: GlassNavigationBar(
            destinations: _destinations,
            index: shell.currentIndex,
            onSelected: _go,
          ),
        ),
      );
    } else {
      final p = context.palette;
      final extended = size == ShellSize.expanded;
      body = Scaffold(
        body: Row(
          children: [
            SafeArea(
              child: NavigationRail(
                backgroundColor: p.surface,
                extended: extended,
                minExtendedWidth: 220,
                selectedIndex: shell.currentIndex,
                onDestinationSelected: _go,
                labelType: extended
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: extended
                      ? FloatingActionButton.extended(
                          onPressed: () => showQuickActions(context),
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                          tooltip: 'Quick actions (Ctrl+Shift+N)',
                        )
                      : FloatingActionButton(
                          onPressed: () => showQuickActions(context),
                          tooltip: 'Quick actions (Ctrl+Shift+N)',
                          child: const Icon(Icons.add),
                        ),
                ),
                destinations: [
                  for (var i = 0; i < _destinations.length; i++)
                    NavigationRailDestination(
                      icon: Icon(_destinations[i].icon),
                      selectedIcon: Icon(_destinations[i].selectedIcon),
                      label: Text(_destinations[i].label),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                    ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: p.glassBorder),
            Expanded(child: shell),
          ],
        ),
      );
    }

    // Keyboard shortcuts only matter with a physical keyboard, but they are
    // harmless elsewhere.
    return CallbackShortcuts(
      bindings: _shortcuts(context),
      child: Focus(autofocus: true, child: body),
    );
  }
}
