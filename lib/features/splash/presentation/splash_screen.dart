import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../design_system/motion/motion_tokens.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../authentication/application/session_controller.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final reduced = Motion.reduced(context);
      if (reduced) {
        _c.value = 1;
      } else {
        await _c.forward();
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (mounted) ref.read(sessionProvider.notifier).finishSplash();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = _c.drive(CurveTween(curve: Curves.easeOut));
    // The wordmark already contains the name, V2 badge and NovaCore credit.
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              image: true,
              label: 'Expenso V2 by NovaCore Techs',
              child: FadeTransition(
                opacity: fade,
                child: ScaleTransition(
                  scale: Tween(begin: 0.9, end: 1.0).animate(fade),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: Image.asset(
                        'assets/images/logo.png',
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.account_balance_wallet,
                          size: 96,
                          color: AppColors.cyan,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            FadeTransition(opacity: fade, child: const BrandLoader()),
          ],
        ),
      ),
    );
  }
}
