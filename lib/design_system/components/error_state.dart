import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';

/// The one way a screen or card says "this could not be loaded".
///
/// Never shows the underlying exception (it can contain paths or data); the
/// message is plain language and, when [onRetry] is given, offers a retry.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.what,
    this.onRetry,
    this.compact = false,
  });

  /// What failed, in lower case and without a verb: "bills", "the report".
  final String what;
  final VoidCallback? onRetry;

  /// A single line for use inside a dashboard card.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final message = 'Could not load $what.';
    if (compact) {
      return Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Icon(
              Icons.error_outline,
              size: 18,
              color: context.palette.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(message, style: t.bodySmall)),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: context.palette.textSecondary,
              ),
              const SizedBox(height: AppSpacing.md),
              Text('Something went wrong', style: t.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '$message Your data is safe on this device.',
                style: t.bodySmall,
                textAlign: TextAlign.center,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.lg),
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
