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

  /// Remaining budget allocations across active categories not yet spent or covered by unpaid bills.
  final int remainingBudgetCommitment;

  int get totalUnpaidBillsAmount =>
      unpaidBills.fold(0, (sum, b) => sum + b.estimatedAmount);

  int get netCashflow => waterfall.totalReceivedIncome - waterfall.totalSpent;

  /// Safe balance after subtracting realized spending AND pending unpaid bills.
  int get safeBalanceAfterUnpaidBills => netCashflow - totalUnpaidBillsAmount;

  /// Uang Bebas: truly unallocated money free from realized expenses,
  /// unpaid bills, AND remaining budget commitments.
  int get freeCash => safeBalanceAfterUnpaidBills - remainingBudgetCommitment;
}

abstract final class MonthlyReportCalculator {
  static MonthlyReportData build({
    required String periodMonth,
    required List<IncomeEntry> incomes,
    required List<CategorySpendingView> categories,
    required List<BillInstance> unpaidBills,
    List<SavingFundView> savingFunds = const [],
  }) {
    final waterfall = WaterfallCalculator.compute(
      incomes: incomes,
      categories: categories,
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

    // Compute remaining budget commitment without double-counting unpaid bills
    // already assigned to a category.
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
      final committedInCat = math.max(limit, item.spent + unpaidInCat);
      final extraReserve = committedInCat - item.spent - unpaidInCat;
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
