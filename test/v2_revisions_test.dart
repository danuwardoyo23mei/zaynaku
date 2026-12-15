import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/household_dao.dart';
import 'package:zaynaku/core/theme/app_colors.dart';
import 'package:zaynaku/core/theme/app_theme.dart';
import 'package:zaynaku/core/update/app_update_service.dart';
import 'package:zaynaku/core/utils/period_helper.dart';
import 'package:zaynaku/features/achievements/domain/achievement_calculator.dart';
import 'package:zaynaku/features/assets/domain/net_worth_calculator.dart';
import 'package:zaynaku/features/budget/domain/waterfall_calculator.dart';
import 'package:zaynaku/features/reports/domain/monthly_report_calculator.dart';

void main() {
  late AppDatabase db;

  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('light and dark themes define explicit legible bodyLarge input text colors', () {
    final light = AppTheme.light(
      baseTextTheme: Typography.material2021().englishLike,
    );
    final dark = AppTheme.dark(
      baseTextTheme: Typography.material2021().englishLike,
    );

    expect(light.textTheme.bodyLarge?.color, AppColors.lightTextPrimary);
    expect(dark.textTheme.bodyLarge?.color, AppColors.darkTextPrimary);
    expect(light.inputDecorationTheme.filled, isTrue);
    expect(dark.inputDecorationTheme.filled, isTrue);
  });

  test('funding accounts track balances on expense, income, transfer, and deletion', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(accounts.length, 3);

    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');

    // Edit account name and purpose
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: 'Dompet Ayah',
      accountType: 'CASH',
      purpose: 'Belanja Pasar',
      balance: 500000,
    );

    // Income into Bank
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 3000000,
      accountId: bank.id,
      note: 'Gaji',
    );

    // Expense from Cash
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    final expId = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 150000,
      categoryId: cats.first.id,
      accountId: cash.id,
      receiptPath: '/tmp/struk_test.jpg',
      note: 'Sayur & lauk',
    );

    // Transfer from Bank to Cash
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'TRANSFER',
      amount: 500000,
      accountId: bank.id,
      toAccountId: cash.id,
      note: 'Tarik Tunai',
    );

    final updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final updatedCash = updatedAccounts.firstWhere((a) => a.id == cash.id);
    final updatedBank = updatedAccounts.firstWhere((a) => a.id == bank.id);

    expect(updatedCash.name, 'Dompet Ayah');
    expect(updatedCash.purpose, 'Belanja Pasar');
    expect(updatedCash.balance, 500000 - 150000 + 500000);
    expect(updatedBank.balance, 3000000 - 500000);

    final allTxs = await db.financeDao.watchAllTransactions(householdId: hhId).first;
    final expTx = allTxs.firstWhere((t) => t.transaction.id == expId);
    expect(expTx.transaction.receiptPath, '/tmp/struk_test.jpg');
    expect(expTx.account?.id, cash.id);

    // Deleting expense restores cash balance
    await db.financeDao.deleteTransaction(expId);
    final afterDeleteAccounts =
        await db.financeDao.watchFundingAccounts(hhId).first;
    expect(
      afterDeleteAccounts.firstWhere((a) => a.id == cash.id).balance,
      1000000,
    );
  });

  test('saving funds monitor collected vs spent balances accurately', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    final fundId = await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Dana Liburan Keluarga',
      priority: 2,
      monthlyLimit: 1000000,
      categoryKind: 'SAVING_FUND',
    );

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'SAVING_IN',
      amount: 1200000,
      categoryId: fundId,
      note: 'Setoran awal',
    );

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 350000,
      categoryId: fundId,
      note: 'Tiket kereta',
    );

    final funds = await db.financeDao
        .watchSavingFundsLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;

    final liburan = funds.firstWhere((f) => f.category.id == fundId);
    expect(liburan.totalCollected, 1200000);
    expect(liburan.totalSpent, 350000);
    expect(liburan.availableBalance, 850000);
  });

  test('installment bill tracks Nominal Lunas and stops recurring once paid off', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;

    final created = await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Cicilan Motor',
      estimatedAmount: 1000000,
      billKind: 'INSTALLMENT',
      totalPayoffAmount: 2500000,
      initialPaidAmount: 500000,
      scheduleType: 'MONTHLY',
      categoryId: cats.first.id,
      dueDay: 10,
      now: DateTime(2026, 12, 1, 9, 0),
    );

    var bills = await db.billDao.watchBillsWithTemplates(hhId).first;
    expect(bills.single.isInstallment, isTrue);
    expect(bills.single.totalPayoffAmount, 2500000);
    expect(bills.single.paidTotalAmount, 500000);
    expect(bills.single.remainingToPayoff, 2000000);

    // Pay 1st installment (1.000.000) -> paidTotal = 1.500.000 (< 2.500.000)
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 1000000,
      categoryId: cats.first.id,
      billInstanceId: created.instance.id,
      note: 'Angsuran 1',
    );
    final nextInst =
        await db.billDao.ensureNextRecurringInstance(created.instance.id);
    expect(nextInst, isNotNull);

    bills = await db.billDao.watchBillsWithTemplates(hhId).first;
    expect(bills.first.paidTotalAmount, 1500000);
    expect(bills.first.remainingToPayoff, 1000000);
    expect(bills.first.isFullyPaidOff, isFalse);

    // Pay remaining payoff (1.000.000) -> reaches Nominal Lunas 2.500.000
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 1000000,
      categoryId: cats.first.id,
      billInstanceId: nextInst!.id,
      note: 'Pelunasan Cicilan',
    );
    final afterPayoff =
        await db.billDao.ensureNextRecurringInstance(nextInst.id);
    expect(afterPayoff, isNull);

    bills = await db.billDao.watchBillsWithTemplates(hhId).first;
    expect(bills.last.isFullyPaidOff, isTrue);
    expect(bills.last.remainingToPayoff, 0);
  });

  test('MonthlyReportCalculator computes freeCash without double-counting unpaid bills inside budget', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Gaji',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 10000000,
      isReceived: true,
    );

    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    final firstCat = cats.first; // limit 2.000.000

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 500000,
      categoryId: firstCat.id,
      note: 'Belanja',
    );

    final bill = await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Tagihan dalam pos pertama',
      estimatedAmount: 300000,
      scheduleType: 'ONCE',
      categoryId: firstCat.id,
      dueDate: DateTime.now().subtract(const Duration(days: 1)),
    );
    await db.billDao.markBillUnpaidPending(billInstanceId: bill.instance.id);

    final incomes = await db.financeDao.watchIncomeEntries(hhId, period).first;
    final catSpending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final unpaidBills =
        await db.billDao.watchUnpaidOrOverdueBills(householdId: hhId).first;

    final report = MonthlyReportCalculator.build(
      periodMonth: period,
      incomes: incomes,
      categories: catSpending,
      unpaidBills: unpaidBills,
    );

    // Total budgeted across 9 defaults:
    // 2.000.000 + 750.000 + 1.500.000 + 500.000 + 1.000.000 + 350.000 + 500.000 + 400.000 + 250.000 = 7.250.000
    // Spent = 500.000, Unpaid (inside firstCat) = 300.000
    // Committed total = 7.250.000, so freeCash = 10.000.000 - 7.250.000 = 2.750.000
    expect(report.waterfall.totalReceivedIncome, 10000000);
    expect(report.waterfall.totalSpent, 500000);
    expect(report.totalUnpaidBillsAmount, 300000);
    expect(report.safeBalanceAfterUnpaidBills, 9200000);
    expect(report.freeCash, 2750000);
  });

  test('asset holdings, contribution from funding account, valuation update, and net worth calculation', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');

    await db.financeDao.upsertFundingAccount(
      id: bank.id,
      householdId: hhId,
      name: bank.name,
      accountType: bank.accountType,
      purpose: bank.purpose,
      balance: 5000000,
    );

    final goldId = await db.financeDao.upsertAssetHolding(
      householdId: hhId,
      name: 'Emas Antam',
      assetType: 'GOLD',
      quantityLabel: '5 gram',
      costBasis: 6000000,
      currentValue: 6500000,
    );

    // Top-up 1.000.000 from Bank account
    await db.financeDao.addAssetContribution(
      assetId: goldId,
      amount: 1000000,
      sourceAccountId: bank.id,
    );

    // Market valuation rises to 8.000.000
    await db.financeDao.updateAssetValuation(
      assetId: goldId,
      newCurrentValue: 8000000,
      newQuantityLabel: '6 gram',
    );

    // Add installment debt with 2.000.000 remaining
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Cicilan Laptop',
      estimatedAmount: 1000000,
      billKind: 'INSTALLMENT',
      totalPayoffAmount: 3000000,
      initialPaidAmount: 1000000,
      scheduleType: 'MONTHLY',
      categoryId: cats.first.id,
      dueDay: 20,
    );

    final latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final latestAssets = await db.financeDao.watchAssetHoldings(hhId).first;
    final latestBills = await db.billDao.watchBillsWithTemplates(hhId).first;

    final netWorth = NetWorthCalculator.compute(
      accounts: latestAccounts,
      assets: latestAssets,
      bills: latestBills,
    );

    expect(netWorth.totalLiquidFunds, 4000000); // 5jt - 1jt allocated
    expect(netWorth.totalAssetsCost, 7000000); // 6jt + 1jt
    expect(netWorth.totalAssetsValue, 8000000);
    expect(netWorth.totalInvestmentGain, 1000000);
    expect(netWorth.totalInstallmentDebt, 2000000);
    expect(netWorth.netWorth, 10000000); // 4jt + 8jt - 2jt
  });

  test('AppUpdateService compares semantic version tags accurately', () {
    expect(AppUpdateService.compareVersions('v0.3.0', '0.2.0'), greaterThan(0));
    expect(AppUpdateService.compareVersions('0.2.0', 'v0.2.0'), 0);
    expect(AppUpdateService.compareVersions('0.2.0', '0.2.1'), lessThan(0));
    expect(AppUpdateService.compareVersions('1.0.0', '0.9.9'), greaterThan(0));
  });

  test('achievements do not unlock on zero spending and never celebrate twice across household migration', () async {
    final now = DateTime(2026, 12, 15, 10, 0);
    const emptySpendWaterfall = WaterfallSummary(
      fixedReceived: 5000000,
      fixedEstimated: 0,
      variableReceived: 0,
      variableEstimated: 0,
      p1: PriorityTierSummary(priority: 1, budgetLimit: 2000000, spent: 0),
      p2: PriorityTierSummary(priority: 2, budgetLimit: 500000, spent: 0),
      p3: PriorityTierSummary(priority: 3, budgetLimit: 250000, spent: 0),
      overBudgetCategories: [],
    );

    final emptyEvals = AchievementCalculator.evaluateAll(
      now: now,
      periodMonth: '2026-12',
      activityDateKeys: const {},
      bills: const [],
      waterfall: emptySpendWaterfall,
    );
    expect(
      emptyEvals
          .firstWhere((e) => e.code == AchievementCalculator.codeMonthlyP1Safe)
          .isAchieved,
      isFalse,
    );
    expect(
      emptyEvals
          .firstWhere(
              (e) => e.code == AchievementCalculator.codeMonthlyCashflowPositive)
          .isAchieved,
      isFalse,
    );

    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    const p1Eval = AchievementEvaluation(
      code: AchievementCalculator.codeMonthlyP1Safe,
      title: 'Penjaga Prioritas 1',
      description: 'Test',
      periodType: 'MONTHLY',
      periodKey: '2026-12',
      progress: 1,
      target: 1,
      isAchieved: true,
    );

    final first = await db.achievementDao.syncEvaluatedAchievements(
      householdId: hhId,
      evaluations: const [p1Eval],
      nowOverride: now,
    );
    expect(first.length, 1);

    // Even if household migrates to a brand-new cloud UUID, do not re-celebrate
    final second = await db.achievementDao.syncEvaluatedAchievements(
      householdId: 'cloud-hh-new-id',
      evaluations: const [p1Eval],
      nowOverride: now.add(const Duration(hours: 12)),
    );
    expect(second, isEmpty);
  });

  test('migrateLocalGuestToCloudHousehold removes stale guest households outbox row', () async {
    final oldHhId = await db.householdDao.ensureLocalHouseholdInitialized();
    await db.householdDao.updateHouseholdSettings(
      householdId: oldHhId,
      name: 'Keluarga Danu',
      monthStartDay: 25,
    );

    const cloudHhId = '22222222-3333-4444-5555-666666666666';
    await db.householdDao.migrateLocalGuestToCloudHousehold(
      oldHouseholdId: oldHhId,
      newHouseholdId: cloudHhId,
      newInviteCode: 'ZYN123',
      cloudUserId: 'cloud-user-1',
      displayName: 'Danu',
    );

    final outbox = await db.financeDao.getPendingOutboxBatch(limit: 50);
    expect(
      outbox.where((o) => o.entityType == 'households' && o.entityId == oldHhId),
      isEmpty,
    );
  });

  test('updateMemberDisplayName & migrateLocalGuestToCloudHousehold align serverMemberId and purge stale member outbox', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final guestUserId =
        await db.householdDao.getMeta(HouseholdDao.metaLocalUserId) ?? '';

    await db.householdDao.updateMemberDisplayName(
      householdId: hhId,
      userId: guestUserId,
      displayName: 'Ayah Danu',
    );

    final guestMembers = await db.householdDao.watchHouseholdMembers(hhId).first;
    expect(guestMembers.single.displayName, 'Ayah Danu');
    expect(
      await db.householdDao.getMeta(HouseholdDao.metaMemberDisplayName),
      'Ayah Danu',
    );
    final guestOutbox = await db.financeDao.getPendingOutboxBatch(limit: 20);
    final oldMemberId = guestMembers.single.id;
    expect(
      guestOutbox.any(
        (o) => o.entityType == 'household_members' && o.entityId == oldMemberId,
      ),
      isTrue,
    );

    // Upgrade to cloud with server-generated household_members.id; stale guest
    // member outbox items must be purged so they cannot collide on (household_id, user_id).
    const cloudHhId = '33333333-4444-5555-6666-777777777777';
    const cloudUserId = '88888888-9999-aaaa-bbbb-cccccccccccc';
    const serverMemberId = 'dddddddd-eeee-ffff-0000-111111111111';

    await db.householdDao.migrateLocalGuestToCloudHousehold(
      oldHouseholdId: hhId,
      newHouseholdId: cloudHhId,
      newInviteCode: 'ZYN999',
      cloudUserId: cloudUserId,
      displayName: 'Ayah Danu',
      serverMemberId: serverMemberId,
    );

    final outboxAfterMigrate =
        await db.financeDao.getPendingOutboxBatch(limit: 50);
    expect(
      outboxAfterMigrate.where((o) => o.entityType == 'household_members'),
      isEmpty,
    );

    final cloudMembers =
        await db.householdDao.watchHouseholdMembers(cloudHhId).first;
    expect(cloudMembers.single.id, serverMemberId);
    expect(cloudMembers.single.userId, cloudUserId);

    // Post-migration nickname update enqueues using serverMemberId
    await db.householdDao.updateMemberDisplayName(
      householdId: cloudHhId,
      userId: cloudUserId,
      displayName: 'Abi Danu',
    );
    final cloudOutbox = await db.financeDao.getPendingOutboxBatch(limit: 50);
    final memberMutation = cloudOutbox
        .where((o) => o.entityType == 'household_members')
        .single;
    expect(memberMutation.entityId, serverMemberId);
  });

  test('coupled mutations enqueue bill_instances, bill_templates, and mirrored income_entries', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;

    final createdBill = await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Cicilan Kulkas',
      estimatedAmount: 500000,
      billKind: 'INSTALLMENT',
      totalPayoffAmount: 2000000,
      initialPaidAmount: 0,
      scheduleType: 'MONTHLY',
      categoryId: cats.first.id,
      dueDay: 15,
    );

    // Clear initial creation outbox items
    final initialBatch = await db.financeDao.getPendingOutboxBatch(limit: 50);
    for (final item in initialBatch) {
      await db.financeDao.markOutboxItemSynced(item.localSeq);
    }

    // Paying installment must enqueue transaction, bill_instances (PAID), and bill_templates (paidTotalAmount)
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 500000,
      categoryId: cats.first.id,
      accountId: accounts.first.id,
      billInstanceId: createdBill.instance.id,
      note: 'Bayar cicilan',
    );

    final billPayOutbox = await db.financeDao.getPendingOutboxBatch(limit: 50);
    expect(
      billPayOutbox.any(
        (o) => o.entityType == 'bill_instances' && o.entityId == createdBill.instance.id,
      ),
      isTrue,
    );
    expect(
      billPayOutbox.any(
        (o) => o.entityType == 'bill_templates' && o.entityId == createdBill.templateId,
      ),
      isTrue,
    );

    // Clear and verify Quick-Input INCOME enqueues both transactions and mirrored income_entries
    for (final item in billPayOutbox) {
      await db.financeDao.markOutboxItemSynced(item.localSeq);
    }
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 350000,
      accountId: accounts.first.id,
      note: 'Bonus Jualan',
    );

    final incomeOutbox = await db.financeDao.getPendingOutboxBatch(limit: 50);
    expect(incomeOutbox.any((o) => o.entityType == 'transactions'), isTrue);
    expect(incomeOutbox.any((o) => o.entityType == 'income_entries'), isTrue);
  });
}
