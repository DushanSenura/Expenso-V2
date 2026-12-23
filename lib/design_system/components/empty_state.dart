import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // Scrolls rather than overflowing in a short box at large text sizes.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: context.palette.textSecondary),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: t.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(message, style: t.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
