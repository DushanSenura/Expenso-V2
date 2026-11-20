import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../domain/budget_calculations.dart';

Color statusColor(BudgetStatus s) => switch (s) {
  BudgetStatus.healthy => AppColors.success,
  BudgetStatus.caution => AppColors.warning,
  BudgetStatus.critical => const Color(0xFFF97316),
  BudgetStatus.exceeded => AppColors.error,
};

String budgetTitle(BudgetPlan p, Map<String, Category> cats) =>
    p.categoryId == null
    ? p.name
    : '${p.name} · ${cats[p.categoryId]?.name ?? 'Category'}';
