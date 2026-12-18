import 'package:intl/intl.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/period_helper.dart';
import '../../budget/domain/waterfall_calculator.dart';

class AchievementEvaluation {
  const AchievementEvaluation({
    required this.code,
    required this.title,
    required this.description,
    required this.periodType, // WEEKLY | MONTHLY
    required this.periodKey,
    required this.progress,
    required this.target,
    required this.isAchieved,
  });

  final String code;
  final String title;
  final String description;
  final String periodType;
  final String periodKey;
  final int progress;
  final int target;
  final bool isAchieved;
}

abstract final class AchievementCalculator {
  static const String codeWeeklyStreak5 = 'WEEKLY_STREAK_5';
  static const String codeWeeklyZeroOverdue = 'WEEKLY_ZERO_OVERDUE';
  static const String codeMonthlyP1Safe = 'MONTHLY_P1_SAFE';
  static const String codeMonthlyCashflowPositive = 'MONTHLY_CASHFLOW_POSITIVE';

  /// Returns Monday 00:00 of the week containing `date` and next Monday 00:00.
  static (DateTime weekStart, DateTime weekEndExclusive) weekBounds(DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final weekStart = dayStart.subtract(Duration(days: dayStart.weekday - 1));
    return (weekStart, weekStart.add(const Duration(days: 7)));
  }

  static String weekKey(DateTime date) {
    final (weekStart, _) = weekBounds(date);
    return DateFormat('yyyy-MM-dd').format(weekStart);
  }

  static List<AchievementEvaluation> evaluateAll({
    required DateTime now,
    required String periodMonth,
    required Set<String> activityDateKeys,
    required List<BillInstance> bills,
    required WaterfallSummary waterfall,
  }) {
    final (wStart, wEnd) = weekBounds(now);
    final wKey = weekKey(now);

    // 1. Weekly active streak (transactions or Nihil days within Mon..Sun)
    var activeDaysThisWeek = 0;
    for (var i = 0; i < 7; i++) {
      final dayKey = PeriodHelper.dateKey(wStart.add(Duration(days: i)));
      if (activityDateKeys.contains(dayKey)) {
        activeDaysThisWeek++;
      }
    }

    // 2. Weekly bill discipline (0 unpaid/overdue bills due up to this week)
    final billsThisWeek = bills.where((b) {
      final due = b.dueAt.toLocal();
      return !due.isBefore(wStart) && due.isBefore(wEnd);
    }).toList();
    final overdueOrPendingThisWeek = billsThisWeek.where((b) {
      final due = b.dueAt.toLocal();
      return b.status == 'UNPAID_PENDING' ||
          (b.status != 'PAID' && due.isBefore(now));
    }).length;
    final paidThisWeek =
        billsThisWeek.where((b) => b.status == 'PAID').length;

    // 3. Monthly Priority 1 discipline (must have real P1 spending and 0 P1 over-budget)
    final p1OverCount = waterfall.overBudgetCategories
        .where((c) => c.category.priority == 1)
        .length;
    final p1Safe = waterfall.p1.budgetLimit > 0 &&
        waterfall.p1.totalRealized > 0 &&
        p1OverCount == 0;

    // 4. Monthly positive cashflow (must have both realized income and outflow)
    final cashflowOk = waterfall.totalReceivedIncome > 0 &&
        waterfall.totalOutflow > 0 &&
        waterfall.totalOutflow <= waterfall.totalReceivedIncome;

    return [
      AchievementEvaluation(
        code: codeWeeklyStreak5,
        title: 'Disiplin Catat Mingguan',
        description: 'Catat transaksi atau tandai nihil minimal 5 hari minggu ini.',
        periodType: 'WEEKLY',
        periodKey: wKey,
        progress: activeDaysThisWeek.clamp(0, 5),
        target: 5,
        isAchieved: activeDaysThisWeek >= 5,
      ),
      AchievementEvaluation(
        code: codeWeeklyZeroOverdue,
        title: 'Minggu Bebas Tunggakan',
        description: 'Semua tagihan jatuh tempo minggu ini tertangani tepat waktu.',
        periodType: 'WEEKLY',
        periodKey: wKey,
        progress: overdueOrPendingThisWeek == 0 && paidThisWeek > 0 ? 1 : 0,
        target: 1,
        isAchieved: overdueOrPendingThisWeek == 0 && paidThisWeek > 0,
      ),
      AchievementEvaluation(
        code: codeMonthlyP1Safe,
        title: 'Penjaga Prioritas 1',
        description: 'Tidak ada pos kebutuhan pokok (Prioritas 1) yang over-budget.',
        periodType: 'MONTHLY',
        periodKey: periodMonth,
        progress: p1Safe ? 1 : 0,
        target: 1,
        isAchieved: p1Safe,
      ),
      AchievementEvaluation(
        code: codeMonthlyCashflowPositive,
        title: 'Keluarga Sehat Finansial',
        description: 'Total pengeluaran tidak melebihi total pemasukan masuk.',
        periodType: 'MONTHLY',
        periodKey: periodMonth,
        progress: cashflowOk ? 1 : 0,
        target: 1,
        isAchieved: cashflowOk,
      ),
    ];
  }
}
