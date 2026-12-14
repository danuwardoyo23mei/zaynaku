import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/assets/assets_screen.dart';
import '../../features/bills/bills_screen.dart';
import '../../features/budget/budget_income_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/reports/reports_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/transactions/transactions_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/home',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return AppShell(navigationShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/home',
              builder: (context, state) => const HomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/budget',
              builder: (context, state) => const BudgetIncomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/bills',
              builder: (context, state) => const BillsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/reports',
              builder: (context, state) => const ReportsScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/transactions',
      parentNavigatorKey: rootNavigatorKey,
      builder: (context, state) => const TransactionsScreen(),
    ),
    GoRoute(
      path: '/assets',
      parentNavigatorKey: rootNavigatorKey,
      builder: (context, state) => const AssetsScreen(),
    ),
  ],
);
