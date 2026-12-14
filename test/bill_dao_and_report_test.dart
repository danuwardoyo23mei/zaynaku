import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/utils/period_helper.dart';
import 'package:zaynaku/features/reports/domain/monthly_report_calculator.dart';
import 'package:zaynaku/features/reports/domain/monthly_report_exporter.dart';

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

  test('bill snooze, unpaid pending, payment, recurring next instance, and report export', () async {
    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
    final cats = await db.financeDao.watchBudgetCategories(hhId).first;
    final listrikCat = cats.firstWhere((c) => c.priority == 1);
    final period = PeriodHelper.currentPeriodMonth();
    final (start, endExcl) = PeriodHelper.periodRange(period);

    // 1. Create monthly bill
    final created = await db.billDao.createBillWithInstance(
      householdId: hhId,
      title: 'Listrik PLN',
      estimatedAmount: 350000,
      scheduleType: 'MONTHLY',
      categoryId: listrikCat.id,
      dueDay: 15,
      reminderHour: 8,
      reminderMinute: 0,
      now: DateTime(2026, 12, 14, 10, 0),
    );
    expect(created.instance.status, 'UPCOMING');

    // 2. User taps "Input Nanti" (Snooze)
    final snoozed = await db.billDao.snoozeBillInstance(
      billInstanceId: created.instance.id,
      snoozedUntil: DateTime(2026, 12, 15, 10, 0),
    );
    expect(snoozed?.status, 'SNOOZED');

    // 3. User taps "Belum Ada Pembayaran"
    final unpaid = await db.billDao.markBillUnpaidPending(
      billInstanceId: created.instance.id,
    );
    expect(unpaid?.status, 'UNPAID_PENDING');

    var unpaidList = await db.billDao
        .watchUnpaidOrOverdueBills(householdId: hhId)
        .first;
    expect(unpaidList.length, 1);
    expect(unpaidList.first.title, 'Listrik PLN');

    // 4. Verify unpaid bill & over-budget appear in Monthly Report + PDF/Text Export
    await db.financeDao.addIncomeEntry(
      householdId: hhId,
      title: 'Gaji Pokok',
      incomeType: 'FIXED',
      periodMonth: period,
      amount: 5000000,
      isReceived: true,
    );
    // Spend over limit on `listrikCat`
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: listrikCat.monthlyLimit + 100000,
      categoryId: listrikCat.id,
      note: 'Belanja ekstra',
    );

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
      unpaidBills: unpaidList,
    );

    expect(report.unpaidBills.length, 1);
    expect(report.totalUnpaidBillsAmount, 350000);
    expect(report.overBudgetItems.length, 1);
    expect(report.overBudgetItems.first.overAmount, 100000);

    final waText = MonthlyReportExporter.buildWhatsAppSummary(
      householdName: 'Keluarga Saya',
      report: report,
    );
    expect(waText, contains('Listrik PLN'));
    expect(waText, contains('Over-Budget'));

    final pdfBytes = await MonthlyReportExporter.buildPdfBytes(
      householdName: 'Keluarga Saya',
      report: report,
    );
    expect(pdfBytes.length, greaterThan(500));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');

    // 5. User taps notification "Input Sekarang" and pays the bill
    await db.financeDao.addTransaction(
      householdId: hhId,
      txType: 'EXPENSE',
      amount: 360000,
      categoryId: listrikCat.id,
      billInstanceId: created.instance.id,
      note: 'Listrik PLN',
    );
    final nextBill =
        await db.billDao.ensureNextRecurringInstance(created.instance.id);

    final paidBill = await db.billDao.getBillInstanceById(created.instance.id);
    expect(paidBill?.status, 'PAID');
    expect(paidBill?.paidTransactionId, isNotNull);

    unpaidList = await db.billDao
        .watchUnpaidOrOverdueBills(householdId: hhId)
        .first;
    expect(unpaidList, isEmpty);

    expect(nextBill, isNotNull);
    expect(nextBill?.periodKey, '2027-01');
    expect(nextBill?.status, 'UPCOMING');
  });
}
