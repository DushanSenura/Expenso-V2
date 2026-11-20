import 'package:flutter/material.dart';

import '../../../design_system/motion/motion_tokens.dart';

/// Shows the current tab with a shared-axis slide + fade when the tab
/// changes, while keeping every tab's state alive (scroll positions,
/// filters). Inactive tabs are hidden, not rebuilt.
class AnimatedBranchContainer extends StatefulWidget {
  const AnimatedBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });
  final int currentIndex;
  final List<Widget> children;

  @override
  State<AnimatedBranchContainer> createState() =>
      _AnimatedBranchContainerState();
}

class _AnimatedBranchContainerState extends State<AnimatedBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.page,
    value: 1,
  );
  int? _previous;

  @override
  void didUpdateWidget(AnimatedBranchContainer old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      _previous = old.currentIndex;
      if (Motion.reduced(context)) {
        _c.value = 1;
        _previous = null;
      } else {
        _c.forward(from: 0).whenComplete(() {
          if (mounted) setState(() => _previous = null);
        });
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _slot(
                i,
                widget.children[i],
                active: i == widget.currentIndex,
                leaving: i == _previous,
                t: t,
              ),
          ],
        );
      },
    );
  }

  Widget _slot(
    int i,
    Widget child, {
    required bool active,
    required bool leaving,
    required double t,
  }) {
    final dir = widget.currentIndex >= (_previous ?? widget.currentIndex)
        ? 1.0
        : -1.0;
    if (!active && !leaving) {
      // Hidden, but alive so state is preserved. Not focusable or announced.
      return Offstage(
        key: ValueKey('tab-$i'),
        child: TickerMode(
          enabled: false,
          child: ExcludeSemantics(child: child),
        ),
      );
    }
    final opacity = active ? t : 1 - t;
    final dx = active ? (1 - t) * 0.04 * dir : -t * 0.04 * dir;
    return IgnorePointer(
      key: ValueKey('tab-$i'),
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: FractionalTranslation(
            translation: Offset(dx, 0),
            child: child,
          ),
        ),
      ),
    );
  }
}
