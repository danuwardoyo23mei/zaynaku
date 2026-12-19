import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/achievements/domain/achievement_calculator.dart';
import '../../features/assets/domain/net_worth_calculator.dart';
import '../../features/auth_household/household_collab_service.dart';
import '../../features/budget/domain/waterfall_calculator.dart';
import '../../features/reports/domain/monthly_report_calculator.dart';
import '../config/app_env.dart';
import '../database/app_database.dart';
import '../database/daos/achievement_dao.dart';
import '../database/daos/bill_dao.dart';
import '../database/daos/finance_dao.dart';
import '../notifications/notification_service.dart';
import '../sync/sync_service.dart';
import '../utils/period_helper.dart';
import '../widgets/sync_status_chip.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService();
  ref.onDispose(service.dispose);
  return service;
});

/// Holds a billInstanceId if the app was launched from a notification tap.
final launchBillInstanceIdProvider = StateProvider<String?>((ref) => null);

/// True if launched from an empathy notification tap ("Catat Sekarang").
final launchQuickInputProvider = StateProvider<bool>((ref) => false);

final syncServiceProvider = Provider<SyncService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final supabase = AppEnv.isCloudSyncConfigured ? Supabase.instance.client : null;
  final service = SyncService(db: db, supabase: supabase);
  ref.onDispose(service.dispose);
  return service;
});

final householdCollabServiceProvider = Provider<HouseholdCollabService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final sync = ref.watch(syncServiceProvider);
  final supabase = AppEnv.isCloudSyncConfigured ? Supabase.instance.client : null;
  return HouseholdCollabService(db: db, syncService: sync, supabase: supabase);
});

final householdMembersProvider = StreamProvider<List<HouseholdMember>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .householdDao
      .watchHouseholdMembers(householdId);
});

/// Bootstraps offline household workspace, auto-restores cloud household when
/// authenticated, and starts SyncService.
final activeHouseholdIdProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  var householdId = await db.householdDao.ensureLocalHouseholdInitialized();

  final collab = ref.read(householdCollabServiceProvider);
  final user = collab.currentUser;
  if (collab.isCloudConfigured && user != null) {
    final alreadyLinked =
        await db.householdDao.hasMemberForUser(householdId, user.id);
    if (!alreadyLinked) {
      try {
        final restoredId = await collab.restoreCloudHouseholdForCurrentUser();
        if (restoredId != null && restoredId.isNotEmpty) {
          return restoredId;
        }
      } catch (_) {
        // Offline or unreachable cloud: fall back cleanly to local workspace.
      }
    }
  }

  await ref.read(syncServiceProvider).start(householdId);
  return householdId;
});

final activeHouseholdProvider = StreamProvider<Household?>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .householdDao
      .watchActiveHousehold(householdId);
});

final currentPeriodMonthProvider = StateProvider<String>((ref) {
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  return PeriodHelper.currentPeriodMonth(
    monthStartDay: household?.monthStartDay ?? 1,
  );
});

final fundingAccountsProvider = StreamProvider<List<FundingAccount>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchFundingAccounts(householdId);
});

final assetHoldingsProvider = StreamProvider<List<AssetHolding>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchAssetHoldings(householdId);
});

final netWorthSummaryProvider = Provider<NetWorthSummary>((ref) {
  final accounts = ref.watch(fundingAccountsProvider).valueOrNull ?? const [];
  final assets = ref.watch(assetHoldingsProvider).valueOrNull ?? const [];
  final bills = ref.watch(billsWithTemplatesProvider).valueOrNull ?? const [];
  return NetWorthCalculator.compute(
    accounts: accounts,
    assets: assets,
    bills: bills,
  );
});

final incomeEntriesProvider = StreamProvider<List<IncomeEntry>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  return ref.watch(appDatabaseProvider).financeDao.watchIncomeEntries(
        householdId,
        periodMonth,
        monthStartDay: household?.monthStartDay ?? 1,
      );
});

final categorySpendingProvider = StreamProvider<List<CategorySpendingView>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final (start, endExclusive) = PeriodHelper.periodRange(
    periodMonth,
    monthStartDay: household?.monthStartDay ?? 1,
  );
  return ref.watch(appDatabaseProvider).financeDao.watchCategorySpendingLive(
        householdId: householdId,
        periodStart: start,
        periodEndExclusive: endExclusive,
      );
});

final savingFundsProvider = StreamProvider<List<SavingFundView>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final (start, endExclusive) = PeriodHelper.periodRange(
    periodMonth,
    monthStartDay: household?.monthStartDay ?? 1,
  );
  return ref.watch(appDatabaseProvider).financeDao.watchSavingFundsLive(
        householdId: householdId,
        periodStart: start,
        periodEndExclusive: endExclusive,
      );
});

final unlinkedExpenseTotalProvider = StreamProvider<int>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final (start, endExclusive) = PeriodHelper.periodRange(
    periodMonth,
    monthStartDay: household?.monthStartDay ?? 1,
  );
  return ref.watch(appDatabaseProvider).financeDao.watchUnlinkedExpenseTotal(
        householdId: householdId,
        periodStart: start,
        periodEndExclusive: endExclusive,
      );
});

final uncategorizedOutflowTotalProvider = StreamProvider<int>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final (start, endExclusive) = PeriodHelper.periodRange(
    periodMonth,
    monthStartDay: household?.monthStartDay ?? 1,
  );
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchUncategorizedOutflowTotal(
        householdId: householdId,
        periodStart: start,
        periodEndExclusive: endExclusive,
      );
});

final accountLedgerIndexProvider =
    StreamProvider<Map<String, AccountTxBalanceInfo>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchAccountLedgerIndex(householdId);
});

final reportFundingAccountsProvider = StreamProvider<List<FundingAccount>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final household = ref.watch(activeHouseholdProvider).valueOrNull;
  final monthStartDay = household?.monthStartDay ?? 1;
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final currentMonth =
      PeriodHelper.currentPeriodMonth(monthStartDay: monthStartDay);
  if (periodMonth.compareTo(currentMonth) < 0) {
    final (_, endExclusive) = PeriodHelper.periodRange(
      periodMonth,
      monthStartDay: monthStartDay,
    );
    return ref
        .watch(appDatabaseProvider)
        .financeDao
        .watchFundingAccountsAt(householdId, endExclusive);
  }
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchFundingAccounts(householdId);
});

final recentTransactionsProvider =
    StreamProvider<List<TransactionWithCategory>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchRecentTransactions(householdId: householdId);
});

final allTransactionsProvider =
    StreamProvider<List<TransactionWithCategory>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .financeDao
      .watchAllTransactions(householdId: householdId);
});

final billTemplatesProvider = StreamProvider<List<BillTemplate>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .billDao
      .watchBillTemplates(householdId);
});

final billInstancesProvider = StreamProvider<List<BillInstance>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .billDao
      .watchBillInstances(householdId)
      .map((list) {
    unawaited(
      ref.read(notificationServiceProvider).syncBillNotifications(list),
    );
    return list;
  });
});

final billsWithTemplatesProvider =
    StreamProvider<List<BillInstanceWithTemplate>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .billDao
      .watchBillsWithTemplates(householdId);
});

final unpaidBillsProvider = StreamProvider<List<BillInstance>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  return ref
      .watch(appDatabaseProvider)
      .billDao
      .watchUnpaidOrOverdueBills(householdId: householdId);
});

final activityDateKeysProvider = StreamProvider<Set<String>>((ref) {
  final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
  if (householdId == null) return const Stream.empty();
  final (wStart, wEnd) = AchievementCalculator.weekBounds(DateTime.now());
  return ref.watch(appDatabaseProvider).financeDao.watchActivityDateKeys(
        householdId: householdId,
        startLocal: wStart,
        endExclusiveLocal: wEnd,
      );
});

final waterfallSummaryProvider = Provider<WaterfallSummary>((ref) {
  final incomes = ref.watch(incomeEntriesProvider).valueOrNull ?? const [];
  final categories =
      ref.watch(categorySpendingProvider).valueOrNull ?? const [];
  final accounts = ref.watch(fundingAccountsProvider).valueOrNull ?? const [];
  final unlinkedSpent = ref.watch(unlinkedExpenseTotalProvider).valueOrNull ?? 0;
  final uncategorizedOutflow =
      ref.watch(uncategorizedOutflowTotalProvider).valueOrNull ?? 0;
  return WaterfallCalculator.compute(
    incomes: incomes,
    categories: categories,
    accounts: accounts,
    unlinkedSpent: unlinkedSpent,
    uncategorizedOutflow: uncategorizedOutflow,
  );
});

final monthlyReportProvider = Provider<MonthlyReportData>((ref) {
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final incomes = ref.watch(incomeEntriesProvider).valueOrNull ?? const [];
  final categories =
      ref.watch(categorySpendingProvider).valueOrNull ?? const [];
  final unpaidBills = ref.watch(unpaidBillsProvider).valueOrNull ?? const [];
  final savingFunds = ref.watch(savingFundsProvider).valueOrNull ?? const [];
  final accounts =
      ref.watch(reportFundingAccountsProvider).valueOrNull ?? const [];
  final unlinkedSpent = ref.watch(unlinkedExpenseTotalProvider).valueOrNull ?? 0;
  final uncategorizedOutflow =
      ref.watch(uncategorizedOutflowTotalProvider).valueOrNull ?? 0;

  return MonthlyReportCalculator.build(
    periodMonth: periodMonth,
    incomes: incomes,
    categories: categories,
    unpaidBills: unpaidBills,
    savingFunds: savingFunds,
    accounts: accounts,
    unlinkedSpent: unlinkedSpent,
    uncategorizedOutflow: uncategorizedOutflow,
  );
});

final achievementEvaluationsProvider = Provider<List<AchievementEvaluation>>((ref) {
  final periodMonth = ref.watch(currentPeriodMonthProvider);
  final activityKeys =
      ref.watch(activityDateKeysProvider).valueOrNull ?? const <String>{};
  final bills = ref.watch(billInstancesProvider).valueOrNull ?? const [];
  final waterfall = ref.watch(waterfallSummaryProvider);

  return AchievementCalculator.evaluateAll(
    now: DateTime.now(),
    periodMonth: periodMonth,
    activityDateKeys: activityKeys,
    bills: bills,
    waterfall: waterfall,
  );
});

final notificationPreferencesProvider =
    FutureProvider<NotificationPreferences>((ref) {
  return ref.watch(appDatabaseProvider).achievementDao.getNotificationPreferences();
});

final pendingOutboxCountProvider = StreamProvider<int>((ref) {
  return ref.watch(appDatabaseProvider).financeDao.watchPendingOutboxCount();
});

final syncPhaseProvider = StreamProvider<SyncEnginePhase>((ref) {
  return ref.watch(syncServiceProvider).phaseStream;
});

final syncVisualStateProvider = Provider<(SyncVisualState, int)>((ref) {
  final pending = ref.watch(pendingOutboxCountProvider).valueOrNull ?? 0;
  final phase = ref.watch(syncPhaseProvider).valueOrNull ?? SyncEnginePhase.idle;
  final service = ref.watch(syncServiceProvider);

  if (!service.isOnline || phase == SyncEnginePhase.offline || pending > 0) {
    if (phase == SyncEnginePhase.syncing) {
      return (SyncVisualState.syncing, pending);
    }
    return (SyncVisualState.offlinePending, pending);
  }
  if (phase == SyncEnginePhase.syncing) {
    return (SyncVisualState.syncing, pending);
  }
  return (SyncVisualState.synced, 0);
});
