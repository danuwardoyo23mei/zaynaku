import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/finance_dao.dart';
import 'package:zaynaku/features/budget/domain/waterfall_calculator.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10);

  IncomeEntry makeIncome({
    required String id,
    required String type,
    required String status,
    required int amount,
  }) {
    return IncomeEntry(
      id: id,
      householdId: 'hh-1',
      title: id,
      incomeType: type,
      periodMonth: '2026-12',
      status: status,
      amount: amount,
      createdAt: now,
      updatedAt: now,
    );
  }

  CategorySpendingView makeCategory({
    required String id,
    required int priority,
    required int limit,
    required int spent,
  }) {
    return CategorySpendingView(
      category: BudgetCategory(
        id: id,
        householdId: 'hh-1',
        name: id,
        priority: priority,
        monthlyLimit: limit,
        targetAmount: 0,
        categoryKind: 'EXPENSE',
        iconKey: 'wallet',
        sortOrder: 1,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
      spent: spent,
    );
  }

  test('safeToSpend excludes ESTIMATED variable income and includes RECEIVED', () {
    final summary = WaterfallCalculator.compute(
      incomes: [
        makeIncome(id: 'gaji', type: 'FIXED', status: 'RECEIVED', amount: 6000000),
        makeIncome(id: 'freelance-est', type: 'VARIABLE', status: 'ESTIMATED', amount: 3000000),
        makeIncome(id: 'freelance-real', type: 'VARIABLE', status: 'RECEIVED', amount: 1000000),
      ],
      categories: [
        makeCategory(id: 'dapur', priority: 1, limit: 2000000, spent: 1500000),
        makeCategory(id: 'darurat', priority: 2, limit: 1000000, spent: 500000),
        makeCategory(id: 'jajan', priority: 3, limit: 300000, spent: 450000),
      ],
    );

    expect(summary.fixedReceived, 6000000);
    expect(summary.variableReceived, 1000000);
    expect(summary.totalEstimatedPending, 3000000);
    expect(summary.totalReceivedIncome, 7000000);
    expect(summary.totalSpent, 2450000);
    expect(summary.safeToSpend, 4550000);
    expect(summary.safetyStatus, WaterfallSafetyStatus.safe);
    expect(summary.overBudgetCategories.length, 1);
    expect(summary.overBudgetCategories.first.category.id, 'jajan');
  });

  test('detects p1Deficit when Priority 1 budget exceeds fixed income', () {
    final summary = WaterfallCalculator.compute(
      incomes: [
        makeIncome(id: 'gaji', type: 'FIXED', status: 'RECEIVED', amount: 4000000),
      ],
      categories: [
        makeCategory(id: 'cicilan', priority: 1, limit: 4500000, spent: 0),
      ],
    );

    expect(summary.safetyStatus, WaterfallSafetyStatus.p1Deficit);
  });
}
