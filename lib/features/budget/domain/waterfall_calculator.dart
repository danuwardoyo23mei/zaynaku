import '../../../core/database/app_database.dart';
import '../../../core/database/daos/finance_dao.dart';

enum WaterfallSafetyStatus { safe, tight, p1Deficit }

class PriorityTierSummary {
  const PriorityTierSummary({
    required this.priority,
    required this.budgetLimit,
    required this.spent,
  });

  final int priority;
  final int budgetLimit;
  final int spent;

  int get remaining => budgetLimit - spent;
  bool get isOverBudget => budgetLimit > 0 ? spent > budgetLimit : spent > 0;
}

class WaterfallSummary {
  const WaterfallSummary({
    required this.fixedReceived,
    required this.fixedEstimated,
    required this.variableReceived,
    required this.variableEstimated,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.overBudgetCategories,
  });

  final int fixedReceived;
  final int fixedEstimated;
  final int variableReceived;
  final int variableEstimated;
  final PriorityTierSummary p1;
  final PriorityTierSummary p2;
  final PriorityTierSummary p3;
  final List<CategorySpendingView> overBudgetCategories;

  int get totalReceivedIncome => fixedReceived + variableReceived;
  int get totalEstimatedPending => fixedEstimated + variableEstimated;
  int get totalFixedPlanned => fixedReceived + fixedEstimated;
  int get totalBudgeted => p1.budgetLimit + p2.budgetLimit + p3.budgetLimit;
  int get totalSpent => p1.spent + p2.spent + p3.spent;

  /// Safe-to-Spend strictly uses REALIZED (received) income, never unreceived estimates.
  int get safeToSpend => totalReceivedIncome - totalSpent;

  /// Remaining fixed income after allocating Priority 1 (Wajib) obligations.
  int get fixedSurplusAfterP1 => totalFixedPlanned - p1.budgetLimit;

  WaterfallSafetyStatus get safetyStatus {
    if (p1.budgetLimit > totalFixedPlanned && totalFixedPlanned > 0) {
      return WaterfallSafetyStatus.p1Deficit;
    }
    if (totalBudgeted > 0 &&
        totalFixedPlanned > 0 &&
        p1.budgetLimit > (totalFixedPlanned * 0.85)) {
      return WaterfallSafetyStatus.tight;
    }
    return WaterfallSafetyStatus.safe;
  }
}

abstract final class WaterfallCalculator {
  static WaterfallSummary compute({
    required List<IncomeEntry> incomes,
    required List<CategorySpendingView> categories,
  }) {
    var fixedReceived = 0;
    var fixedEstimated = 0;
    var variableReceived = 0;
    var variableEstimated = 0;

    for (final entry in incomes) {
      if (entry.deletedAt != null) continue;
      final isReceived = entry.status == 'RECEIVED';
      if (entry.incomeType == 'FIXED') {
        if (isReceived) {
          fixedReceived += entry.amount;
        } else {
          fixedEstimated += entry.amount;
        }
      } else {
        if (isReceived) {
          variableReceived += entry.amount;
        } else {
          variableEstimated += entry.amount;
        }
      }
    }

    var p1Limit = 0;
    var p1Spent = 0;
    var p2Limit = 0;
    var p2Spent = 0;
    var p3Limit = 0;
    var p3Spent = 0;
    final overBudget = <CategorySpendingView>[];

    for (final item in categories) {
      final limit = item.category.monthlyLimit;
      final spent = item.spent;
      switch (item.category.priority) {
        case 1:
          p1Limit += limit;
          p1Spent += spent;
        case 2:
          p2Limit += limit;
          p2Spent += spent;
        default:
          p3Limit += limit;
          p3Spent += spent;
      }

      if ((limit > 0 && spent > limit) || (limit == 0 && spent > 0)) {
        overBudget.add(item);
      }
    }

    overBudget.sort(
      (a, b) => (b.spent - b.category.monthlyLimit)
          .compareTo(a.spent - a.category.monthlyLimit),
    );

    return WaterfallSummary(
      fixedReceived: fixedReceived,
      fixedEstimated: fixedEstimated,
      variableReceived: variableReceived,
      variableEstimated: variableEstimated,
      p1: PriorityTierSummary(priority: 1, budgetLimit: p1Limit, spent: p1Spent),
      p2: PriorityTierSummary(priority: 2, budgetLimit: p2Limit, spent: p2Spent),
      p3: PriorityTierSummary(priority: 3, budgetLimit: p3Limit, spent: p3Spent),
      overBudgetCategories: overBudget,
    );
  }
}
