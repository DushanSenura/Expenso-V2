import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import 'motion_tokens.dart';

/// Compresses its child while pressed, lifts slightly on mouse hover, shows
/// a focus ring for keyboard users, and fires haptic feedback on tap.
///
/// Enter and Space activate it, so every clay card/button is operable
/// without a pointer.
class PressAnimation extends StatefulWidget {
  const PressAnimation({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.borderRadius = AppRadii.md,
  });
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double borderRadius;

  @override
  State<PressAnimation> createState() => _PressAnimationState();
}

class _PressAnimationState extends State<PressAnimation> {
  bool _down = false;
  bool _hover = false;
  bool _focus = false;

  bool get _enabled => widget.onTap != null;

  void _press(bool v) {
    if (_enabled && _down != v) setState(() => _down = v);
  }

  void _activate() {
    HapticFeedback.selectionClick();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scale = _down ? 0.96 : (_hover ? 1.012 : 1.0);
    return Semantics(
      button: _enabled,
      enabled: _enabled,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapCancel: () => _press(false),
          onTapUp: (_) => _press(false),
          onTap: _enabled ? _activate : null,
          child: AnimatedScale(
            scale: scale,
            duration: Motion.d(context, Motion.press),
            curve: Motion.ease,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: _focus
                    ? Border.all(color: AppColors.cyan, width: 2)
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
