import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/household_dao.dart';
import 'package:zaynaku/core/notifications/notification_service.dart';
import 'package:zaynaku/core/providers/app_providers.dart';
import 'package:zaynaku/core/sync/sync_service.dart';
import 'package:zaynaku/core/utils/money_formatter.dart';
import 'package:zaynaku/core/utils/period_helper.dart';
import 'package:zaynaku/core/widgets/searchable_dropdown_field.dart';
import 'package:zaynaku/features/budget/domain/waterfall_calculator.dart';
import 'package:zaynaku/features/reports/domain/monthly_report_calculator.dart';
import 'package:zaynaku/features/transactions/quick_input_sheet.dart';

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

  test('ThousandsSeparatorInputFormatter groups digits with dots and parses back cleanly', () {
    final formatter = ThousandsSeparatorInputFormatter();

    final step1 = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: '1000000',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    expect(step1.text, '1.000.000');
    expect(step1.selection.baseOffset, 9);
    expect(MoneyFormatter.parseIdr(step1.text), 1000000);

    // Editing in the middle preserves cursor position accurately
    final step2 = formatter.formatEditUpdate(
      step1,
      const TextEditingValue(
        text: '1.5000.000',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    expect(step2.text, '15.000.000');
    expect(step2.selection.baseOffset, 2);

    // Negative support
    final negFormatter = ThousandsSeparatorInputFormatter(allowNegative: true);
    final neg = negFormatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: '-250000',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    expect(neg.text, '-250.000');
    expect(MoneyFormatter.parseIdr(neg.text, allowNegative: true), -250000);
    expect(MoneyFormatter.formatDigits(1250000), '1.250.000');
  });

  testWidgets('SearchableDropdownField filters options while typing and updates selection', (tester) async {
    String? selected = '1';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(16),
              child: SearchableDropdownField<String>(
                label: 'Pos Anggaran',
                selectedValue: selected,
                options: const [
                  SearchableDropdownOption(
                    value: '1',
                    label: 'P1 • Belanja Dapur',
                    searchTerms: 'dapur sayur',
                  ),
                  SearchableDropdownOption(
                    value: '2',
                    label: 'P1 • Listrik PLN',
                    searchTerms: 'listrik token',
                  ),
                  SearchableDropdownOption(
                    value: '3',
                    label: 'P2 • Dana Pendidikan',
                    searchTerms: 'sekolah anak',
                  ),
                ],
                onChanged: (v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('P1 • Belanja Dapur'), findsOneWidget);

    // Tap field to open & type "listrik"
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(find.text('P1 • Listrik PLN'), findsOneWidget);
    expect(find.text('P2 • Dana Pendidikan'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'listrik');
    await tester.pumpAndSettle();

    expect(find.text('P1 • Listrik PLN'), findsOneWidget);
    expect(find.text('P2 • Dana Pendidikan'), findsNothing);

    await tester.tap(find.text('P1 • Listrik PLN'));
    await tester.pumpAndSettle();

    expect(selected, '2');
    expect(find.text('P1 • Listrik PLN'), findsOneWidget);
  });

  test('deleteBudgetCategory soft-deletes category, enqueues outbox, and keeps transactions intact', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    final catId = await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Pos Sementara',
      priority: 3,
      monthlyLimit: 300000,
    );

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 50000,
      categoryId: catId,
      note: 'Jajan test',
    );

    var cats = await db.financeDao.watchBudgetCategories(hhId).first;
    expect(cats.any((c) => c.id == catId), isTrue);

    await db.financeDao.deleteBudgetCategory(catId);

    cats = await db.financeDao.watchBudgetCategories(hhId).first;
    expect(cats.any((c) => c.id == catId), isFalse);

    final spending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    expect(spending.any((s) => s.category.id == catId), isFalse);

    final outbox = await db.financeDao.getPendingOutboxBatch(limit: 50);
    expect(
      outbox.any(
        (o) =>
            o.entityType == 'budget_categories' &&
            o.entityId == catId &&
            o.operation == 'DELETE',
      ),
      isTrue,
    );

    final allTxs = await db.financeDao.watchAllTransactions(householdId: hhId).first;
    expect(allTxs.any((t) => t.transaction.note == 'Jajan test'), isTrue);
  });

  test('Waterfall & MonthlyReport include FundingAccount initial balances without double-counting', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');

    // User starts using app with existing balance: Bank 10jt, Tunai 1jt (Total 11jt)
    await db.financeDao.upsertFundingAccount(
      id: bank.id,
      householdId: hhId,
      name: bank.name,
      accountType: bank.accountType,
      balance: 10000000,
    );
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: cash.name,
      accountType: cash.accountType,
      balance: 1000000,
    );

    // Spend 500rb from Tunai (Tunai becomes 500rb, Total Kantong Dana = 10.5jt)
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 500000,
      categoryId: cats.first.id,
      accountId: cash.id,
      note: 'Belanja awal',
    );

    // Receive Gaji 4jt into Bank (Bank becomes 14jt, Total Kantong Dana = 14.5jt)
    await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Gaji Pokok',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 4000000,
      isReceived: true,
      accountId: bank.id,
    );

    final latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final incomes = await db.financeDao.watchIncomeEntries(hhId, period).first;
    final catSpending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final unlinkedSpent = await db.financeDao
        .watchUnlinkedExpenseTotal(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;

    final report = MonthlyReportCalculator.build(
      periodMonth: period,
      incomes: incomes,
      categories: catSpending,
      unpaidBills: const [],
      accounts: latestAccounts,
      unlinkedSpent: unlinkedSpent,
    );

    expect(report.waterfall.totalFundingBalance, 14500000);
    expect(report.waterfall.totalReceivedIncome, 4000000);
    expect(report.waterfall.totalSpent, 500000);
    expect(report.netCashflow, 3500000);
    // Must reflect 14.5jt (not 3.5jt and not 14.5jt + 3.5jt = 18jt)
    expect(report.waterfall.safeToSpend, 14500000);
    expect(report.availableCashBeforeBills, 14500000);
    expect(report.safeBalanceAfterUnpaidBills, 14500000);
  });

  test('Saving fund and installment budgets count monthly plan in totals and cashflow, not long-term target', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    // Clear default categories so totals are exact and easy to assert
    final defaults = await db.financeDao.watchBudgetCategories(hhId).first;
    for (final c in defaults) {
      await db.financeDao.deleteBudgetCategory(c.id);
    }

    // P1: Rutin 2jt + Cicilan 1.5jt/bln (Target lunas 30jt)
    await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Belanja Dapur',
      priority: 1,
      monthlyLimit: 2000000,
      categoryKind: 'EXPENSE',
    );
    await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Cicilan Motor',
      priority: 1,
      monthlyLimit: 1500000,
      targetAmount: 30000000,
      categoryKind: 'INSTALLMENT',
    );

    // P2: Tabungan Pendidikan 1jt/bln (Target tabungan 50jt)
    final savingId = await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Dana Pendidikan',
      priority: 2,
      monthlyLimit: 1000000,
      targetAmount: 50000000,
      categoryKind: 'SAVING_FUND',
    );

    // P3: Hiburan 500rb
    await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Hiburan',
      priority: 3,
      monthlyLimit: 500000,
      categoryKind: 'EXPENSE',
    );

    // Fixed income 6jt received into Bank
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');
    await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Gaji',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 6000000,
      isReceived: true,
      accountId: bank.id,
    );

    // Deposit 400rb into Dana Pendidikan (deducted from Bank)
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'SAVING_IN',
      amount: 400000,
      categoryId: savingId,
      accountId: bank.id,
      deductFromAccountOnSaving: true,
      note: 'Setor bulanan',
    );

    final latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final incomes = await db.financeDao.watchIncomeEntries(hhId, period).first;
    final catSpending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;

    final report = MonthlyReportCalculator.build(
      periodMonth: period,
      incomes: incomes,
      categories: catSpending,
      unpaidBills: const [],
      accounts: latestAccounts,
    );

    // P1 = 3.5jt, P2 = 1jt, P3 = 500rb, Total = 5jt (NOT 80jt!)
    expect(report.waterfall.p1.budgetLimit, 3500000);
    expect(report.waterfall.p2.budgetLimit, 1000000);
    expect(report.waterfall.p3.budgetLimit, 500000);
    expect(report.waterfall.totalBudgeted, 5000000);
    expect(report.waterfall.safetyStatus, WaterfallSafetyStatus.safe);
    expect(report.plannedCashflowSurplus, 1000000); // 6jt - 5jt

    // Saving fund realization for the month is 400rb, leaving 600rb remaining in P2 commitment
    final savingView =
        catSpending.firstWhere((c) => c.category.id == savingId);
    expect(savingView.savedInPeriod, 400000);
    expect(savingView.category.targetAmount, 50000000);

    // Remaining commitment: Dapur 2jt + Cicilan 1.5jt + Pendidikan (1jt - 400rb = 600rb) + Hiburan 500rb = 4.6jt
    // Bank balance: 6jt - 400rb = 5.6jt; freeCash = 5.6jt - 4.6jt = 1jt!
    expect(report.remainingBudgetCommitment, 4600000);
    expect(report.freeCash, 1000000);
  });

  test('updateIncomeEntry and deleteIncomeEntry adjust funding account balances accurately', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');

    final entryId = await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Gaji Awal',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 5000000,
      isReceived: true,
      accountId: bank.id,
    );

    var updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(updatedAccounts.firstWhere((a) => a.id == bank.id).balance, 5000000);

    // Edit amount on same received account: 5jt -> 6.5jt
    await db.financeDao.updateIncomeEntry(
      entryId: entryId,
      title: 'Gaji Revisi',
      incomeType: 'FIXED',
      amount: 6500000,
      isReceived: true,
      accountId: bank.id,
    );
    updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(updatedAccounts.firstWhere((a) => a.id == bank.id).balance, 6500000);

    // Move income from Bank to Tunai and change type
    await db.financeDao.updateIncomeEntry(
      entryId: entryId,
      title: 'Gaji Tunai',
      incomeType: 'VARIABLE',
      amount: 2000000,
      isReceived: true,
      accountId: cash.id,
    );
    updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(updatedAccounts.firstWhere((a) => a.id == bank.id).balance, 0);
    expect(updatedAccounts.firstWhere((a) => a.id == cash.id).balance, 2000000);

    // Delete income (including duplicate delete guard)
    await db.financeDao.deleteIncomeEntry(entryId);
    await db.financeDao.deleteIncomeEntry(entryId);

    updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(updatedAccounts.firstWhere((a) => a.id == cash.id).balance, 0);
    final entries = await db.financeDao.watchIncomeEntries(hhId, period).first;
    expect(entries, isEmpty);
  });

  testWidgets('SearchableDropdownField opens cleanly inside AlertDialog without intrinsic error', (tester) async {
    String? selected = 'a';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Dialog Test'),
                    content: SearchableDropdownField<String>(
                      label: 'Sumber Dana',
                      selectedValue: selected,
                      options: const [
                        SearchableDropdownOption(value: 'a', label: 'Bank BCA'),
                        SearchableDropdownOption(value: 'b', label: 'Dompet Tunai'),
                      ],
                      onChanged: (v) => selected = v,
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(find.text('Dompet Tunai'), findsOneWidget);
    await tester.tap(find.text('Dompet Tunai'));
    await tester.pumpAndSettle();
    expect(selected, 'b');
  });

  test('switchToCloudHouseholdAndCleanGuest restores cloud household & removes unused guest seed', () async {
    final freshGuestId = await db.householdDao.ensureLocalHouseholdInitialized();
    const cloudHhId = 'aaaa1111-2222-3333-4444-555566667777';
    const cloudUserId = 'bbbb1111-2222-3333-4444-555566667777';

    // Simulate snapshot already pulled for cloudHhId
    await db.into(db.households).insert(
          HouseholdsCompanion.insert(
            id: cloudHhId,
            name: 'Keluarga Danu & Rina',
            inviteCode: 'DR2026',
            monthStartDay: const Value(25),
          ),
        );
    await db.into(db.householdMembers).insert(
          HouseholdMembersCompanion.insert(
            id: 'mem-1',
            householdId: cloudHhId,
            userId: cloudUserId,
            displayName: 'Danu',
            role: const Value('OWNER'),
          ),
        );

    await db.householdDao.switchToCloudHouseholdAndCleanGuest(
      oldGuestHouseholdId: freshGuestId,
      cloudHouseholdId: cloudHhId,
      cloudUserId: cloudUserId,
      displayName: 'Danu',
    );

    expect(
      await db.householdDao.getMeta(HouseholdDao.metaActiveHouseholdId),
      cloudHhId,
    );
    expect(
      await db.householdDao.getMeta(HouseholdDao.metaMemberDisplayName),
      'Danu',
    );
    expect(
      await db.householdDao.watchActiveHousehold(freshGuestId).first,
      isNull,
    );

    final restoredHh = await db.householdDao.watchActiveHousehold(cloudHhId).first;
    expect(restoredHh?.name, 'Keluarga Danu & Rina');
    expect(restoredHh?.monthStartDay, 25);
    expect(await db.householdDao.hasMemberForUser(cloudHhId, cloudUserId), isTrue);
  });

  test('updateMemberDisplayName strictly updates matching userId without overwriting spouse identity', () async {
    const cloudHhId = 'cccc1111-2222-3333-4444-555566667777';
    const ownerUserId = 'owner-user-1';
    const partnerUserId = 'partner-user-2';

    await db.into(db.households).insert(
          HouseholdsCompanion.insert(
            id: cloudHhId,
            name: 'Keluarga Harmonis',
            inviteCode: 'HRM123',
          ),
        );
    await db.into(db.householdMembers).insert(
          HouseholdMembersCompanion.insert(
            id: 'm-owner',
            householdId: cloudHhId,
            userId: ownerUserId,
            displayName: 'Ayah Danu',
            role: const Value('OWNER'),
          ),
        );
    await db.into(db.householdMembers).insert(
          HouseholdMembersCompanion.insert(
            id: 'm-partner',
            householdId: cloudHhId,
            userId: partnerUserId,
            displayName: 'Ibu Rina',
            role: const Value('PARTNER'),
          ),
        );

    // Unlinked userId must NOT overwrite Ayah Danu
    await db.householdDao.updateMemberDisplayName(
      householdId: cloudHhId,
      userId: 'unknown-user-3',
      displayName: 'Penyusup',
    );
    var members = await db.householdDao.watchHouseholdMembers(cloudHhId).first;
    expect(
      members.firstWhere((m) => m.userId == ownerUserId).displayName,
      'Ayah Danu',
    );
    expect(
      members.firstWhere((m) => m.userId == partnerUserId).displayName,
      'Ibu Rina',
    );

    // Partner updates her own name -> only Ibu Rina changes, Ayah Danu untouched
    await db.householdDao.updateMemberDisplayName(
      householdId: cloudHhId,
      userId: partnerUserId,
      displayName: 'Bunda Rina',
    );
    members = await db.householdDao.watchHouseholdMembers(cloudHhId).first;
    expect(
      members.firstWhere((m) => m.userId == ownerUserId).displayName,
      'Ayah Danu',
    );
    expect(
      members.firstWhere((m) => m.userId == partnerUserId).displayName,
      'Bunda Rina',
    );
  });

  test('SyncService.start and NotificationService handle repeated post-login calls safely', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final fakeConn = _FakeConnectivity();
    final sync = SyncService(db: db, connectivity: fakeConn);
    await sync.start(hhId);
    await sync.start(hhId);
    expect(fakeConn.checkCount, 1);
    await sync.syncNow(householdId: hhId);
    await sync.dispose();

    final notif = NotificationService();
    await notif.syncBillNotifications(const []);
    await notif.cancelBillNotification('non-existent');
    await notif.dispose();
  });

  test('BillDao.deleteBill removes bill instance & template and enqueues outbox', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final created = await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Internet Rumah',
      estimatedAmount: 350000,
      scheduleType: 'MONTHLY',
      dueDay: 15,
    );

    var bills = await db.billDao.watchBillsWithTemplates(hhId).first;
    expect(bills.length, 1);

    final deletedIds = await db.billDao.deleteBill(
      billInstanceId: created.instance.id,
    );
    expect(deletedIds, contains(created.instance.id));

    bills = await db.billDao.watchBillsWithTemplates(hhId).first;
    expect(bills, isEmpty);
    final templates = await db.billDao.watchBillTemplates(hhId).first;
    expect(templates, isEmpty);
  });

  test('SAVING_FUND & INSTALLMENT categories auto-sync bills and saving deposits deduct balance & count in outflow', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');

    await db.financeDao.upsertFundingAccount(
      id: bank.id,
      householdId: hhId,
      name: bank.name,
      accountType: bank.accountType,
      balance: 5000000,
    );

    final eduCatId = await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Dana Pendidikan Anak',
      priority: 2,
      monthlyLimit: 1000000,
      targetAmount: 20000000,
      categoryKind: 'SAVING_FUND',
    );
    final linkedBill = await db.billDao.upsertLinkedBillForCategory(
      householdId: hhId,
      categoryId: eduCatId,
      title: 'Dana Pendidikan Anak',
      monthlyAmount: 1000000,
      categoryKind: 'SAVING_FUND',
      targetAmount: 20000000,
      dueDay: 5,
    );
    expect(linkedBill, isNotNull);

    // Pay saving bill: deducts Bank (5jt -> 4jt), marks bill PAID, updates SavingFund & Rincian Pengeluaran
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'SAVING_IN',
      amount: 1000000,
      categoryId: eduCatId,
      accountId: bank.id,
      billInstanceId: linkedBill!.id,
      deductFromAccountOnSaving: true,
      note: 'Setor Dana Pendidikan Anak',
    );

    final updatedAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(updatedAccounts.firstWhere((a) => a.id == bank.id).balance, 4000000);

    final funds = await db.financeDao
        .watchSavingFundsLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final eduFund = funds.firstWhere((f) => f.category.id == eduCatId);
    expect(eduFund.totalCollected, 1000000);

    final catSpending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final summary = WaterfallCalculator.compute(
      incomes: const [],
      categories: catSpending,
      accounts: updatedAccounts,
    );
    expect(summary.totalOutflow, 1000000);
    expect(summary.p2.totalRealized, 1000000);
    expect(summary.safeToSpend, 4000000);

    // Drawdown (- Pakai) from already-deposited saving fund (accountId: null)
    // must reduce SavingFund.availableBalance without double-deducting safeToSpend or outflow.
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 300000,
      categoryId: eduCatId,
      note: 'Pakai Dana Pendidikan Anak',
    );
    final fundsAfterUse = await db.financeDao
        .watchSavingFundsLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final eduAfterUse = fundsAfterUse.firstWhere((f) => f.category.id == eduCatId);
    expect(eduAfterUse.totalCollected, 1000000);
    expect(eduAfterUse.totalSpent, 300000);
    expect(eduAfterUse.availableBalance, 700000);

    final spendingAfterUse = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final unlinkedSpent = await db.financeDao
        .watchUnlinkedExpenseTotal(
          householdId: hhId,
          periodStart: start,
          periodEndExclusive: endExcl,
        )
        .first;
    final summaryAfterUse = WaterfallCalculator.compute(
      incomes: const [],
      categories: spendingAfterUse,
      accounts: updatedAccounts,
      unlinkedSpent: unlinkedSpent,
    );
    expect(summaryAfterUse.totalOutflow, 1000000);
    expect(summaryAfterUse.safeToSpend, 4000000);
  });

  test('Deleting quick-input INCOME transaction also removes mirrored IncomeEntry and keeps Tunai balance exact', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final period = PeriodHelper.currentPeriodMonth();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;

    // Initial Tunai 1.150.000 - expenses 489.000 = 661.000
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: 'Tunai',
      accountType: 'CASH',
      balance: 1150000,
    );
    final exp1 = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 489000,
      categoryId: cats.first.id,
      accountId: cash.id,
      note: 'Belanja awal',
    );
    expect(exp1, isNotEmpty);

    // Quick-input INCOME 300.000 + 400.000 -> Tunai becomes 1.361.000
    final incTx1 = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 300000,
      accountId: cash.id,
      note: 'Tambahan 1',
    );
    final incTx2 = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 400000,
      accountId: cash.id,
      note: 'Tambahan 2',
    );

    var latestCash = (await db.financeDao.watchFundingAccounts(hhId).first)
        .firstWhere((a) => a.id == cash.id);
    expect(latestCash.balance, 1361000);
    var entries = await db.financeDao.watchIncomeEntries(hhId, period).first;
    expect(entries.length, 2);

    // Delete from Transaksi -> mirrored IncomeEntries must ALSO disappear, and Tunai returns cleanly to 661.000!
    await db.financeDao.deleteTransaction(incTx1);
    await db.financeDao.deleteTransaction(incTx2);

    latestCash = (await db.financeDao.watchFundingAccounts(hhId).first)
        .firstWhere((a) => a.id == cash.id);
    expect(latestCash.balance, 661000);
    entries = await db.financeDao.watchIncomeEntries(hhId, period).first;
    expect(entries, isEmpty);
  });

  test(
      'Balance anchor (balanceAsOf) ignores backdated txs before anchor and maintains chronological running balances',
      () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;

    final anchor = DateTime(2026, 12, 10, 12, 0);
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: 'Tunai',
      accountType: 'CASH',
      balance: 1150000,
      balanceAsOf: anchor,
    );

    // Backdated BEFORE anchor -> should NOT change post-anchor balance
    final oldExpId = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 200000,
      categoryId: cats.first.id,
      accountId: cash.id,
      note: 'Belanja kemarin',
      occurredAt: DateTime(2026, 12, 9, 18, 0),
    );

    // Post-anchor at 15:00
    final laterExpId = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 489000,
      categoryId: cats.first.id,
      accountId: cash.id,
      note: 'Belanja sore',
      occurredAt: DateTime(2026, 12, 10, 15, 0),
    );

    // Backdated BETWEEN anchor (12:00) and laterExpId (15:00)
    final midIncId = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 300000,
      accountId: cash.id,
      note: 'Pemasukan siang',
      occurredAt: DateTime(2026, 12, 10, 13, 0),
    );

    final updatedCash = (await db.financeDao.watchFundingAccounts(hhId).first)
        .firstWhere((a) => a.id == cash.id);
    expect(updatedCash.openingBalance, 1150000);
    expect(updatedCash.balance, 961000); // 1.150.000 + 300.000 - 489.000

    final ledger = await db.financeDao.watchAccountLedgerIndex(hhId).first;
    expect(ledger[oldExpId]?.beforeAnchor, isTrue);
    expect(ledger[midIncId]?.beforeAnchor, isFalse);
    expect(ledger[midIncId]?.balanceAfter, 1450000);
    expect(ledger[laterExpId]?.beforeAnchor, isFalse);
    expect(ledger[laterExpId]?.balanceAfter, 961000);
  });

  test(
      'updateTransaction moves timestamps across anchor/account deterministically and syncs mirrored IncomeEntry',
      () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');
    final bank = accounts.firstWhere((a) => a.accountType == 'BANK');

    final anchor = DateTime(2026, 12, 10, 10, 0);
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: 'Tunai',
      accountType: 'CASH',
      balance: 1000000,
      balanceAsOf: anchor,
    );
    await db.financeDao.upsertFundingAccount(
      id: bank.id,
      householdId: hhId,
      name: 'Bank',
      accountType: 'BANK',
      balance: 500000,
      balanceAsOf: anchor,
    );

    final txId = await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'INCOME',
      amount: 250000,
      accountId: cash.id,
      note: 'Bonus tunai',
      occurredAt: DateTime(2026, 12, 11, 9, 0),
    );
    var latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(latestAccounts.firstWhere((a) => a.id == cash.id).balance, 1250000);

    // Edit: switch account to Bank, increase nominal to 400.000, and timestamp to 2026-12-12
    await db.financeDao.updateTransaction(
      txId: txId,
      amount: 400000,
      accountId: bank.id,
      note: 'Bonus transfer',
      occurredAt: DateTime(2026, 12, 12, 14, 30),
    );

    latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(latestAccounts.firstWhere((a) => a.id == cash.id).balance, 1000000);
    expect(latestAccounts.firstWhere((a) => a.id == bank.id).balance, 900000);

    final decEntries =
        await db.financeDao.watchIncomeEntries(hhId, '2026-12').first;
    expect(decEntries.length, 1);
    expect(decEntries.first.amount, 400000);
    expect(decEntries.first.accountId, bank.id);
    expect(decEntries.first.title, 'Bonus transfer');

    // Edit again: backdate BEFORE anchor -> Bank returns to 500.000
    await db.financeDao.updateTransaction(
      txId: txId,
      amount: 400000,
      accountId: bank.id,
      note: 'Bonus sebelum acuan',
      occurredAt: DateTime(2026, 12, 9, 8, 0),
    );
    latestAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(latestAccounts.firstWhere((a) => a.id == bank.id).balance, 500000);
  });

  test(
      'Report period alignment: receivedAt bucketing, uncategorized outflow, and watchFundingAccountsAt historical balance',
      () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
    final cash = accounts.firstWhere((a) => a.accountType == 'CASH');
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;

    // Anchor on 2026-10-01 with opening 1.000.000
    await db.financeDao.upsertFundingAccount(
      id: cash.id,
      householdId: hhId,
      name: 'Tunai',
      accountType: 'CASH',
      balance: 1000000,
      balanceAsOf: DateTime(2026, 10, 1, 0, 0),
    );

    // Income stored with periodMonth '2026-12' (default monthStartDay=1 for Dec 10),
    // yet under monthStartDay=25, Dec 10 falls in '2026-11' [Nov 25, Dec 25), NOT '2026-12'.
    await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Bonus 10 Des',
      incomeType: 'FIXED',
      periodMonth: '2026-12',
      amount: 2000000,
      isReceived: true,
      receivedAt: DateTime(2026, 12, 10, 10, 0),
      accountId: cash.id,
    );

    final novIncomes = await db.financeDao
        .watchIncomeEntries(hhId, '2026-11', monthStartDay: 25)
        .first;
    final decIncomes = await db.financeDao
        .watchIncomeEntries(hhId, '2026-12', monthStartDay: 25)
        .first;
    expect(novIncomes.length, 1);
    expect(novIncomes.first.title, 'Bonus 10 Des');
    expect(decIncomes, isEmpty);

    // Add uncategorized & deleted-category expenses on Dec 15-16 (inside '2026-11' [Nov 25, Dec 25))
    final tempCatId = await db.financeDao.upsertBudgetCategory(
      householdId: hhId,
      name: 'Pos Sementara',
      priority: 3,
      monthlyLimit: 500000,
    );
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 120000,
      categoryId: tempCatId,
      accountId: cash.id,
      note: 'Belanja lalu pos dihapus',
      occurredAt: DateTime(2026, 12, 15, 11, 0),
    );
    await db.financeDao.deleteBudgetCategory(tempCatId);

    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 80000,
      categoryId: null,
      accountId: cash.id,
      note: 'Tanpa kategori',
      occurredAt: DateTime(2026, 12, 16, 11, 0),
    );

    final (novStart, novEnd) =
        PeriodHelper.periodRange('2026-11', monthStartDay: 25);
    final uncatOutflow = await db.financeDao
        .watchUncategorizedOutflowTotal(
          householdId: hhId,
          periodStart: novStart,
          periodEndExclusive: novEnd,
        )
        .first;
    expect(uncatOutflow, 200000);

    final catSpending = await db.financeDao
        .watchCategorySpendingLive(
          householdId: hhId,
          periodStart: novStart,
          periodEndExclusive: novEnd,
        )
        .first;
    final wf = WaterfallCalculator.compute(
      incomes: novIncomes,
      categories: catSpending,
      uncategorizedOutflow: uncatOutflow,
    );
    expect(wf.totalOutflow, 200000);

    // Historical balance at 2026-12-11 (after Dec 10 income, before Dec 15-16 expenses): 3.000.000
    final midDecAccounts = await db.financeDao
        .watchFundingAccountsAt(hhId, DateTime(2026, 12, 11, 23, 59))
        .first;
    expect(midDecAccounts.firstWhere((a) => a.id == cash.id).balance, 3000000);

    // Live balance includes Dec expenses: 2.800.000
    final liveAccounts = await db.financeDao.watchFundingAccounts(hhId).first;
    expect(liveAccounts.firstWhere((a) => a.id == cash.id).balance, 2800000);
    expect(cats, isNotEmpty);
  });

  testWidgets('QuickInputSheet displays date-time picker and edit mode state',
      (tester) async {
    late Transaction tx;
    await tester.runAsync(() async {
      final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
      final accounts = await db.financeDao.watchFundingAccounts(hhId).first;
      final cats = await db.financeDao.watchBudgetCategories(hhId).first;
      final txId = await db.financeDao.addTransaction(
        householdId: hhId,
        txType: 'EXPENSE',
        amount: 75000,
        categoryId: cats.first.id,
        accountId: accounts.first.id,
        note: 'Beli Susu Anak',
        occurredAt: DateTime(2026, 12, 18, 9, 15),
      );
      tx = await (db.select(db.transactions)..where((t) => t.id.equals(txId)))
          .getSingle();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeHouseholdIdProvider.overrideWith((ref) => tx.householdId),
          categorySpendingProvider.overrideWith((ref) => Stream.value(const [])),
          fundingAccountsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: QuickInputSheet(existingTransaction: tx),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tanggal & Jam Transaksi'), findsOneWidget);
    expect(find.text('Simpan Perubahan'), findsOneWidget);
    expect(find.text('Beli Susu Anak'), findsOneWidget);
    expect(find.text('Rp75.000'), findsOneWidget);
  });
}

class _FakeConnectivity implements Connectivity {
  int checkCount = 0;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    checkCount++;
    return const [ConnectivityResult.wifi];
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}
