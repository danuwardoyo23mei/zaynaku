import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/household_dao.dart';
import 'package:zaynaku/core/utils/period_helper.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('initializes local household and default P1-P3 categories', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final categories = await db.financeDao.watchBudgetCategories(hhId).first;

    expect(hhId, isNotEmpty);
    expect(categories.length, 9);
    expect(categories.where((c) => c.priority == 1).length, 4);
    expect(categories.where((c) => c.priority == 2).length, 3);
    expect(categories.where((c) => c.priority == 3).length, 2);
  });

  test('income entry transition and expense transaction update streams & outbox', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    final entryId = await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Freelance UI',
      incomeType: 'VARIABLE',
      periodMonth: period,
      amount: 1500000,
      isReceived: false,
    );

    var entries = await db.financeDao.watchIncomeEntries(hhId, period).first;
    expect(entries.single.status, 'ESTIMATED');

    await db.financeDao.markIncomeReceived(
      entryId: entryId,
      actualAmount: 1750000,
    );
    entries = await db.financeDao.watchIncomeEntries(hhId, period).first;
    expect(entries.single.status, 'RECEIVED');
    expect(entries.single.amount, 1750000);

    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    final firstCat = cats.first;

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 250000,
      categoryId: firstCat.id,
      note: 'Belanja mingguan',
    );

    final spending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final matched = spending.firstWhere((s) => s.category.id == firstCat.id);
    expect(matched.spent, 250000);

    final outboxCount = await db.financeDao.watchPendingOutboxCount().first;
    expect(outboxCount, 3);
  });

  test('recordNihilSpendingToday stores activity date metadata', () async {
    await db.householdDao.ensureLocalHouseholdInitialized();
    await db.financeDao.recordNihilSpendingToday();

    final lastNihil = await db.householdDao.getMeta(HouseholdDao.metaLastNihilDate);
    final lastActivity =
        await db.householdDao.getMeta(HouseholdDao.metaLastActivityDate);

    expect(lastNihil, PeriodHelper.dateKey(DateTime.now()));
    expect(lastActivity, isNotNull);
  });
}
