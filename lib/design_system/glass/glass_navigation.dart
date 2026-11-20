import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../motion/motion_tokens.dart';
import 'glass_card.dart';

class NavDestination {
  const NavDestination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Floating liquid-glass bottom bar with animated active indicator.
class GlassNavigationBar extends StatelessWidget {
  const GlassNavigationBar({
    super.key,
    required this.destinations,
    required this.index,
    required this.onSelected,
  });
  final List<NavDestination> destinations;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The bar has a fixed height, so cap how far system text scaling can
    // grow its labels; the rest of the app scales fully.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: _build(context, p),
    );
  }

  Widget _build(BuildContext context, ExpensoPalette p) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: GlassCard(
        radius: AppRadii.pill,
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            for (var i = 0; i < destinations.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: destinations[i].label,
                  child: InkResponse(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSelected(i);
                    },
                    child: AnimatedContainer(
                      duration: Motion.d(context, Motion.small),
                      curve: Motion.ease,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        color: i == index
                            ? AppColors.primaryBlue.withValues(alpha: 0.28)
                            : Colors.transparent,
                      ),
                      // The label is announced by the Semantics wrapper.
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedScale(
                              scale: i == index ? 1.12 : 1,
                              duration: Motion.d(context, Motion.small),
                              child: Icon(
                                i == index
                                    ? destinations[i].selectedIcon
                                    : destinations[i].icon,
                                color: i == index
                                    ? AppColors.cyan
                                    : p.textSecondary,
                              ),
                            ),
                            Text(
                              destinations[i].label,
                              style: TextStyle(
                                fontSize: 11,
                                // Full-strength text on glass: the dimmer secondary
                                // colour fails contrast on translucent surfaces.
                                color: p.textPrimary,
                                fontWeight: i == index
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
