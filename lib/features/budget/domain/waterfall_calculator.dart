import '../../../core/database/app_database.dart';
import '../../../core/database/daos/finance_dao.dart';

enum WaterfallSafetyStatus { safe, tight, p1Deficit }

class PriorityTierSummary {
  const PriorityTierSummary({
    required this.priority,
    required this.budgetLimit,
    required this.spent,
    this.saved = 0,
  });

  final int priority;
  final int budgetLimit;
  final int spent;
  final int saved;

  int get totalRealized => spent + saved;
  int get remaining => budgetLimit - totalRealized;
  bool get isOverBudget =>
      budgetLimit > 0 ? totalRealized > budgetLimit : totalRealized > 0;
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
    this.totalFundingBalance = 0,
    this.hasFundingAccounts = false,
    this.unlinkedReceivedIncome = 0,
    this.unlinkedSpent = 0,
    this.uncategorizedOutflow = 0,
  });

  final int fixedReceived;
  final int fixedEstimated;
  final int variableReceived;
  final int variableEstimated;
  final PriorityTierSummary p1;
  final PriorityTierSummary p2;
  final PriorityTierSummary p3;
  final List<CategorySpendingView> overBudgetCategories;

  /// Sum of current balances across active FundingAccounts (Tunai, E-Wallet, Bank).
  final int totalFundingBalance;
  final bool hasFundingAccounts;

  /// Period income/expenses not linked to any FundingAccount (prevents double-counting).
  final int unlinkedReceivedIncome;
  final int unlinkedSpent;
  final int uncategorizedOutflow;

  int get totalReceivedIncome => fixedReceived + variableReceived;
  int get totalEstimatedPending => fixedEstimated + variableEstimated;
  int get totalFixedPlanned => fixedReceived + fixedEstimated;
  int get totalPlannedIncome => totalReceivedIncome + totalEstimatedPending;
  int get totalBudgeted => p1.budgetLimit + p2.budgetLimit + p3.budgetLimit;
  int get totalSpent => p1.spent + p2.spent + p3.spent + uncategorizedOutflow;
  int get totalSaved => p1.saved + p2.saved + p3.saved;
  int get totalOutflow => totalSpent + totalSaved;
  int get monthlyNetCashflow => totalReceivedIncome - totalOutflow;

  /// Planned monthly cashflow surplus/deficit: planned income minus monthly budget plans.
  int get plannedCashflowSurplus => totalPlannedIncome - totalBudgeted;

  /// Safe-to-Spend reflects real current liquid balance from FundingAccounts plus
  /// any unlinked period cashflow; falls back to realized cashflow when no accounts exist.
  int get safeToSpend => hasFundingAccounts
      ? (totalFundingBalance + unlinkedReceivedIncome - unlinkedSpent)
      : (totalReceivedIncome - totalSpent);

  /// Remaining fixed income after allocating Priority 1 (Wajib) monthly plans.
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
    List<FundingAccount> accounts = const [],
    int unlinkedSpent = 0,
    int uncategorizedOutflow = 0,
  }) {
    final activeAccounts =
        accounts.where((a) => a.deletedAt == null && a.isActive).toList();
    final hasFundingAccounts = activeAccounts.isNotEmpty;
    final totalFundingBalance =
        activeAccounts.fold<int>(0, (sum, a) => sum + a.balance);

    var fixedReceived = 0;
    var fixedEstimated = 0;
    var variableReceived = 0;
    var variableEstimated = 0;
    var unlinkedReceivedIncome = 0;

    for (final entry in incomes) {
      if (entry.deletedAt != null) continue;
      final isReceived = entry.status == 'RECEIVED';
      if (isReceived &&
          (entry.accountId == null || entry.accountId!.isEmpty)) {
        unlinkedReceivedIncome += entry.amount;
      }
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
    var p1Saved = 0;
    var p2Limit = 0;
    var p2Spent = 0;
    var p2Saved = 0;
    var p3Limit = 0;
    var p3Spent = 0;
    var p3Saved = 0;
    final overBudget = <CategorySpendingView>[];

    for (final item in categories) {
      // Strictly use monthlyLimit (monthly expense limit or monthly saving/installment plan),
      // never targetAmount (overall reference target).
      final limit = item.category.monthlyLimit;
      final spent = item.cashflowSpent;
      final saved = item.savedInPeriod;
      switch (item.category.priority) {
        case 1:
          p1Limit += limit;
          p1Spent += spent;
          p1Saved += saved;
        case 2:
          p2Limit += limit;
          p2Spent += spent;
          p2Saved += saved;
        default:
          p3Limit += limit;
          p3Spent += spent;
          p3Saved += saved;
      }

      if (item.category.categoryKind != 'SAVING_FUND' &&
          ((limit > 0 && spent > limit) || (limit == 0 && spent > 0))) {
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
      p1: PriorityTierSummary(
        priority: 1,
        budgetLimit: p1Limit,
        spent: p1Spent,
        saved: p1Saved,
      ),
      p2: PriorityTierSummary(
        priority: 2,
        budgetLimit: p2Limit,
        spent: p2Spent,
        saved: p2Saved,
      ),
      p3: PriorityTierSummary(
        priority: 3,
        budgetLimit: p3Limit,
        spent: p3Spent,
        saved: p3Saved,
      ),
      overBudgetCategories: overBudget,
      totalFundingBalance: totalFundingBalance,
      hasFundingAccounts: hasFundingAccounts,
      unlinkedReceivedIncome: unlinkedReceivedIncome,
      unlinkedSpent: unlinkedSpent,
      uncategorizedOutflow: uncategorizedOutflow,
    );
  }
}
