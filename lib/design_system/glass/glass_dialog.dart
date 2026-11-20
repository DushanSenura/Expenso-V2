import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';
import 'glass_card.dart';

/// Liquid-glass replacement for [AlertDialog] with the same shape: a title,
/// content and action buttons. It is announced to screen readers as a dialog
/// and is kept to a readable width.
class GlassAlertDialog extends StatelessWidget {
  const GlassAlertDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
  });
  final Widget title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: GlassCard(
          radius: AppRadii.lg,
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.titleMedium,
                  child: Semantics(header: true, child: title),
                ),
                const SizedBox(height: AppSpacing.md),
                Flexible(child: SingleChildScrollView(child: content)),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppSpacing.sm,
                    children: actions,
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
