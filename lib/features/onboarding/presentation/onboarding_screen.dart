import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/motion/motion_tokens.dart';
import '../../authentication/application/session_controller.dart';

class _Page {
  const _Page(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const _pages = [
  _Page(
    Icons.account_balance_wallet_outlined,
    'Track Every Expense',
    'Record income and spending in seconds and see exactly where your money goes.',
  ),
  _Page(
    Icons.donut_large_outlined,
    'Plan Your Budget',
    'Set limits by category and period and watch your progress in real time.',
  ),
  _Page(
    Icons.savings_outlined,
    'Achieve Your Goals',
    'Create savings goals, fund them, and track every milestone.',
  ),
  _Page(
    Icons.insights_outlined,
    'Understand Your Money',
    'Clear reports and insights, with all data kept privately on your device.',
  ),
];

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int i) => _controller.animateToPage(
    i,
    duration: Motion.d(context, Motion.page),
    curve: Motion.ease,
  );

  void _done() => ref.read(sessionProvider.notifier).completeOnboarding();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final last = _index == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: last ? null : _done,
                child: const Text('Skip'),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClayCard(
                          padding: const EdgeInsets.all(40),
                          radius: AppRadii.lg,
                          child: Icon(
                            _pages[i].icon,
                            size: 88,
                            color: AppColors.cyan,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxl),
                        Text(
                          _pages[i].title,
                          style: t.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _pages[i].body,
                          style: t.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _pages.length; i++)
                  AnimatedContainer(
                    duration: Motion.d(context, Motion.small),
                    margin: const EdgeInsets.all(4),
                    width: i == _index ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: i == _index
                          ? AppColors.cyan
                          : context.palette.textSecondary.withValues(alpha: .4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Row(
                children: [
                  if (_index > 0)
                    OutlinedButton(
                      onPressed: () => _go(_index - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: last ? _done : () => _go(_index + 1),
                    child: Text(last ? 'Get Started' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
