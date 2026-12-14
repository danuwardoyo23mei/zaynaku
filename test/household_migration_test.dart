import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/household_dao.dart';
import 'package:zaynaku/core/utils/period_helper.dart';

void main() {
  test('migrateLocalGuestToCloudHousehold rebinds all local records and enqueues outbox', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final oldHhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();

    await db.financeDao.addIncomeEntry(
      householdId: oldHhId,
      title: 'Gaji Tetap',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 6000000,
      isReceived: true,
    );

    final cats = await db.financeDao.watchBudgetCategories(oldHhId).first;
    await db.financeDao.addTransaction(
      householdId: oldHhId,
      txType: 'EXPENSE',
      amount: 120000,
      categoryId: cats.first.id,
      note: 'Belanja awal',
    );

    const cloudHhId = '11111111-2222-3333-4444-555555555555';
    await db.householdDao.migrateLocalGuestToCloudHousehold(
      oldHouseholdId: oldHhId,
      newHouseholdId: cloudHhId,
      newInviteCode: 'ZYN999',
      cloudUserId: 'user-cloud-1',
      displayName: 'Danu',
    );

    expect(
      await db.householdDao.getMeta(HouseholdDao.metaActiveHouseholdId),
      cloudHhId,
    );

    final migratedHh = await db.householdDao.watchActiveHousehold(cloudHhId).first;
    expect(migratedHh?.inviteCode, 'ZYN999');

    final migratedCats = await db.financeDao.watchBudgetCategories(cloudHhId).first;
    expect(migratedCats.length, 9);

    final migratedIncomes =
        await db.financeDao.watchIncomeEntries(cloudHhId, period).first;
    expect(migratedIncomes.length, 1);

    final migratedTxs =
        await db.financeDao.watchRecentTransactions(householdId: cloudHhId).first;
    expect(migratedTxs.length, 1);

    final outboxCount = await db.financeDao.watchPendingOutboxCount().first;
    expect(outboxCount, greaterThanOrEqualTo(11));
  });
}
