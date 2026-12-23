import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/accounts/presentation/account_detail_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/settings/presentation/finance_settings_screen.dart';
import '../../features/shell/presentation/animated_branch_container.dart';
import '../../features/backup/presentation/backup_screen.dart';
import '../../features/export/presentation/export_screen.dart';
import '../../features/audit/presentation/audit_history_screen.dart';
import '../../features/merchants/presentation/merchant_detail_screen.dart';
import '../../features/merchants/presentation/merchants_screen.dart';
import '../../features/notifications/presentation/notification_screens.dart';
import '../../features/tags/presentation/tag_detail_screen.dart';
import '../../features/tags/presentation/tags_screen.dart';
import '../../features/financial_insights/presentation/insight_screens.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/bills/data/payment_recorder.dart';
import '../../features/bills/presentation/bills_screen.dart';
import '../../features/bills/presentation/obligation_detail_screen.dart';
import '../../features/bills/presentation/obligation_form_screen.dart';
import '../../features/fixed_deposits/presentation/fd_screens.dart';
import '../../features/money_calendar/presentation/money_calendar_screen.dart';
import '../../features/recurring_transactions/presentation/recurring_detail_screen.dart';
import '../../features/recurring_transactions/presentation/recurring_form_screen.dart';
import '../../features/recurring_transactions/presentation/recurring_screen.dart';
import '../../features/subscriptions/presentation/subscriptions_screen.dart';
import '../../features/budgets/presentation/budget_detail_screen.dart';
import '../../features/budgets/presentation/budget_form_screen.dart';
import '../../features/savings_automation/presentation/automation_screen.dart';
import '../../features/savings_goals/presentation/goal_detail_screen.dart';
import '../../features/savings_goals/presentation/goal_form_screen.dart';
import '../../features/dashboard/presentation/customize_dashboard_screen.dart';
import '../../features/accounts/presentation/account_form_screen.dart';
import '../../features/accounts/presentation/accounts_screen.dart';
import '../../features/categories/presentation/categories_screen.dart';
import '../../features/transactions/domain/transaction_input.dart';
import '../../features/transactions/presentation/transaction_detail_screen.dart';
import '../../features/transactions/presentation/transaction_form_screen.dart';
import '../../features/authentication/application/session_controller.dart';
import '../../features/authentication/presentation/lock_screen.dart';
import '../../features/authentication/presentation/pin_setup_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/profile/presentation/profile_setup_screen.dart';
import '../../features/settings/presentation/security_settings_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';

import '../../features/budgets/presentation/budgets_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/more/presentation/more_screen.dart';
import '../../features/savings_goals/presentation/goals_screen.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/transactions/presentation/transactions_screen.dart';
import 'route_names.dart';
import 'transitions.dart';

/// Pure redirect rule, kept separate so it can be unit tested.
String? launchRedirect(SessionState s, String loc) {
  if (!s.splashDone) return loc == RouteNames.splash ? null : RouteNames.splash;
  if (!s.onboardingDone) {
    return loc == RouteNames.onboarding ? null : RouteNames.onboarding;
  }
  if (!s.profileDone) {
    const allowed = {RouteNames.profileSetup, RouteNames.pinSetup};
    return allowed.contains(loc) ? null : RouteNames.profileSetup;
  }
  if (s.locked) return loc == RouteNames.lock ? null : RouteNames.lock;
  const entry = {
    RouteNames.splash,
    RouteNames.onboarding,
    RouteNames.profileSetup,
    RouteNames.lock,
  };
  return entry.contains(loc) ? RouteNames.home : null;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: RouteNames.splash,
    refreshListenable: refresh,
    redirect: (context, state) =>
        launchRedirect(ref.read(sessionProvider), state.uri.path),
    routes: [
      GoRoute(path: RouteNames.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(
        path: RouteNames.onboarding,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: RouteNames.profileSetup,
        builder: (_, _) => const ProfileSetupScreen(),
      ),
      GoRoute(path: RouteNames.lock, builder: (_, _) => const LockScreen()),
      GoRoute(
        path: RouteNames.pinSetup,
        builder: (_, s) => PinSetupScreen(
          fromOnboarding: s.uri.queryParameters['onboarding'] == '1',
        ),
      ),
      GoRoute(
        path: RouteNames.security,
        builder: (_, _) => const SecuritySettingsScreen(),
      ),
      GoRoute(
        path: '/accounts',
        builder: (_, _) => const AccountsScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const AccountFormScreen()),
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                AccountDetailScreen(accountId: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    AccountFormScreen(accountId: s.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: '/categories', builder: (_, _) => const CategoriesScreen()),
      GoRoute(path: '/activity', builder: (_, _) => const AuditHistoryScreen()),
      GoRoute(
        path: '/tags',
        builder: (_, _) => const TagsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => TagDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/merchants',
        builder: (_, _) => const MerchantsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                MerchantDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/calendar',
        builder: (_, _) => const MoneyCalendarScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, s) => NotificationCenterScreen(
          itemMissing: s.uri.queryParameters['missing'] == '1',
        ),
      ),
      GoRoute(
        path: '/settings/notifications',
        builder: (_, _) => const NotificationSettingsScreen(),
      ),
      GoRoute(path: '/backup', builder: (_, _) => const BackupScreen()),
      GoRoute(path: '/export', builder: (_, _) => const ExportScreen()),
      GoRoute(
        path: '/settings/profile',
        builder: (_, _) => const ProfileSetupScreen(editing: true),
      ),
      GoRoute(
        path: '/settings/finance',
        builder: (_, _) => const FinanceSettingsScreen(),
      ),
      GoRoute(path: '/about', builder: (_, _) => const AboutScreen()),
      GoRoute(
        path: '/reports',
        pageBuilder: (_, s) => fadeThroughPage(s, const ReportsScreen()),
        routes: [
          GoRoute(
            path: 'health',
            builder: (_, _) => const FinancialHealthScreen(),
          ),
          GoRoute(path: 'insights', builder: (_, _) => const InsightsScreen()),
          GoRoute(
            path: 'forecast',
            builder: (_, _) => const CashForecastScreen(),
          ),
          GoRoute(
            path: 'weekly',
            builder: (_, _) => const WeeklyReviewScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/subscriptions',
        builder: (_, _) => const SubscriptionsScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, _) =>
                const ObligationFormScreen(kind: ObligationKind.subscription),
          ),
          GoRoute(
            path: ':id',
            builder: (_, s) => ObligationDetailScreen(
              kind: ObligationKind.subscription,
              id: s.pathParameters['id']!,
            ),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) => ObligationFormScreen(
                  kind: ObligationKind.subscription,
                  id: s.pathParameters['id'],
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/bills',
        builder: (_, _) => const BillsScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, _) =>
                const ObligationFormScreen(kind: ObligationKind.bill),
          ),
          GoRoute(
            path: ':id',
            builder: (_, s) => ObligationDetailScreen(
              kind: ObligationKind.bill,
              id: s.pathParameters['id']!,
            ),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) => ObligationFormScreen(
                  kind: ObligationKind.bill,
                  id: s.pathParameters['id'],
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/recurring',
        builder: (_, _) => const RecurringScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const RecurringFormScreen()),
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                RecurringDetailScreen(ruleId: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    RecurringFormScreen(ruleId: s.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/fixed-deposits',
        builder: (_, _) => const FixedDepositsScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (_, _) => const FixedDepositFormScreen(),
          ),
          GoRoute(
            path: 'calculator',
            builder: (_, _) => const FdCalculatorScreen(),
          ),
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                FixedDepositDetailScreen(id: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    FixedDepositFormScreen(id: s.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/budgets/new',
        builder: (_, _) => const BudgetFormScreen(),
      ),
      GoRoute(
        path: '/budgets/:id',
        builder: (_, s) =>
            BudgetDetailScreen(budgetId: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, s) =>
                BudgetFormScreen(budgetId: s.pathParameters['id']),
          ),
        ],
      ),
      GoRoute(path: '/goals/new', builder: (_, _) => const GoalFormScreen()),
      GoRoute(
        path: '/goals/automation',
        builder: (_, _) => const AutomationScreen(),
      ),
      GoRoute(
        path: '/goals/:id',
        builder: (_, s) => GoalDetailScreen(goalId: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, s) => GoalFormScreen(goalId: s.pathParameters['id']),
          ),
        ],
      ),
      GoRoute(
        path: '/dashboard/customize',
        builder: (_, _) => const CustomizeDashboardScreen(),
      ),
      GoRoute(
        path: '/transactions/new',
        pageBuilder: (_, s) => scaleFadePage(
          s,
          TransactionFormScreen(
            initialType: s.uri.queryParameters['type'] ?? TxType.expense,
            initialAccountId: s.uri.queryParameters['account'],
          ),
        ),
      ),
      GoRoute(
        path: '/transactions/:id',
        builder: (_, s) => TransactionDetailScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, s) =>
                TransactionEditScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => AppShell(shell: shell),
        navigatorContainerBuilder: (context, shell, children) =>
            AnimatedBranchContainer(
              currentIndex: shell.currentIndex,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.home,
                pageBuilder: (c, s) =>
                    fadeThroughPage(s, const DashboardScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.transactions,
                pageBuilder: (c, s) =>
                    fadeThroughPage(s, const TransactionsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.budgets,
                pageBuilder: (c, s) =>
                    fadeThroughPage(s, const BudgetsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.goals,
                pageBuilder: (c, s) => fadeThroughPage(s, const GoalsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.more,
                pageBuilder: (c, s) => fadeThroughPage(s, const MoreScreen()),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
