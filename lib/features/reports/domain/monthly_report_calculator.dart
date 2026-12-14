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
  });

  final String periodMonth;
  final WaterfallSummary waterfall;
  final List<BillInstance> unpaidBills;
  final List<OverBudgetItem> overBudgetItems;

  int get totalUnpaidBillsAmount =>
      unpaidBills.fold(0, (sum, b) => sum + b.estimatedAmount);

  int get netCashflow => waterfall.totalReceivedIncome - waterfall.totalSpent;

  /// Safe balance after subtracting realized spending AND pending unpaid bills.
  int get safeBalanceAfterUnpaidBills => netCashflow - totalUnpaidBillsAmount;
}

abstract final class MonthlyReportCalculator {
  static MonthlyReportData build({
    required String periodMonth,
    required List<IncomeEntry> incomes,
    required List<CategorySpendingView> categories,
    required List<BillInstance> unpaidBills,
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

    return MonthlyReportData(
      periodMonth: periodMonth,
      waterfall: waterfall,
      unpaidBills: unpaidBills,
      overBudgetItems: overBudgetItems,
    );
  }
}
