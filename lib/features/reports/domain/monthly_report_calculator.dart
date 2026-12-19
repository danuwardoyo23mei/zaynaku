import 'dart:math' as math;
import '../../../core/database/app_database.dart';
import '../../../core/database/daos/finance_dao.dart';
import '../../budget/domain/waterfall_calculator.dart';

class OverBudgetItem {
  const OverBudgetItem({
    required this.categoryName,
    required this.priority,
    required this.limit,
    required this.spent,
  });

  final String categoryName;
  final int priority;
  final int limit;
  final int spent;

  int get overAmount => spent - limit;
  double get overPercent => limit <= 0 ? 100.0 : ((spent - limit) / limit) * 100;
}

class MonthlyReportData {
  const MonthlyReportData({
    required this.periodMonth,
    required this.waterfall,
    required this.unpaidBills,
    required this.overBudgetItems,
    this.savingFunds = const [],
    this.remainingBudgetCommitment = 0,
  });

  final String periodMonth;
  final WaterfallSummary waterfall;
  final List<BillInstance> unpaidBills;
  final List<OverBudgetItem> overBudgetItems;
  final List<SavingFundView> savingFunds;

  /// Remaining monthly budget allocations across active categories not yet realized.
  final int remainingBudgetCommitment;

  int get totalUnpaidBillsAmount =>
      unpaidBills.fold(0, (sum, b) => sum + b.estimatedAmount);

  /// Realized period cashflow: income received minus expenses spent this period.
  int get netCashflow => waterfall.monthlyNetCashflow;

  /// Current available liquid balance (includes FundingAccounts + unlinked period cashflow).
  int get availableCashBeforeBills => waterfall.safeToSpend;

  /// Safe balance after subtracting pending unpaid bills from current available balance.
  int get safeBalanceAfterUnpaidBills =>
      availableCashBeforeBills - totalUnpaidBillsAmount;

  /// Uang Bebas: truly unallocated money free from unpaid bills and remaining monthly budget commitments.
  int get freeCash => safeBalanceAfterUnpaidBills - remainingBudgetCommitment;

  /// Planned monthly cashflow surplus/deficit: planned income minus monthly budget plans.
  int get plannedCashflowSurplus => waterfall.plannedCashflowSurplus;
}

abstract final class MonthlyReportCalculator {
  static MonthlyReportData build({
    required String periodMonth,
    required List<IncomeEntry> incomes,
    required List<CategorySpendingView> categories,
    required List<BillInstance> unpaidBills,
    List<SavingFundView> savingFunds = const [],
    List<FundingAccount> accounts = const [],
    int unlinkedSpent = 0,
    int uncategorizedOutflow = 0,
  }) {
    final waterfall = WaterfallCalculator.compute(
      incomes: incomes,
      categories: categories,
      accounts: accounts,
      unlinkedSpent: unlinkedSpent,
      uncategorizedOutflow: uncategorizedOutflow,
    );

    final overBudgetItems = waterfall.overBudgetCategories
        .map(
          (item) => OverBudgetItem(
            categoryName: item.category.name,
            priority: item.category.priority,
            limit: item.category.monthlyLimit,
            spent: item.spent,
          ),
        )
        .toList();

    // Compute remaining monthly budget commitment without double-counting unpaid bills
    // already assigned to a category. For SAVING_FUND, only monthlyLimit (not targetAmount)
    // is reserved, minus any deposits already made in this period.
    final unpaidByCategory = <String, int>{};
    for (final bill in unpaidBills) {
      final catId = bill.categoryId;
      if (catId != null && catId.isNotEmpty) {
        unpaidByCategory[catId] =
            (unpaidByCategory[catId] ?? 0) + bill.estimatedAmount;
      }
    }

    var remainingBudgetCommitment = 0;
    for (final item in categories) {
      final limit = item.category.monthlyLimit;
      if (limit <= 0) continue;
      final unpaidInCat = unpaidByCategory[item.category.id] ?? 0;
      final realizedInCat = item.category.categoryKind == 'SAVING_FUND'
          ? (item.savedInPeriod + item.cashflowSpent)
          : item.cashflowSpent;
      final committedInCat = math.max(limit, realizedInCat + unpaidInCat);
      final extraReserve = committedInCat - realizedInCat - unpaidInCat;
      if (extraReserve > 0) {
        remainingBudgetCommitment += extraReserve;
      }
    }

    return MonthlyReportData(
      periodMonth: periodMonth,
      waterfall: waterfall,
      unpaidBills: unpaidBills,
      overBudgetItems: overBudgetItems,
      savingFunds: savingFunds,
      remainingBudgetCommitment: remainingBudgetCommitment,
    );
  }
}
