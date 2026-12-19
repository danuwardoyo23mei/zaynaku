import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'daos/achievement_dao.dart';
import 'daos/bill_dao.dart';
import 'daos/finance_dao.dart';
import 'daos/household_dao.dart';

part 'app_database.g.dart';

class Households extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get inviteCode => text()();
  IntColumn get monthStartDay => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class HouseholdMembers extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get userId => text()();
  TextColumn get displayName => text()();
  TextColumn get role => text().withDefault(const Constant('PARTNER'))();
  DateTimeColumn get joinedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class FundingAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  TextColumn get accountType =>
      text().withDefault(const Constant('CASH'))(); // CASH | EWALLET | BANK
  TextColumn get purpose => text().withDefault(const Constant(''))();
  IntColumn get balance => integer().withDefault(const Constant(0))();
  IntColumn get openingBalance => integer().withDefault(const Constant(0))();
  DateTimeColumn get balanceAsOf => dateTime().nullable()();
  TextColumn get iconKey => text().withDefault(const Constant('wallet'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AssetHoldings extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  TextColumn get assetType => text().withDefault(
        const Constant('GOLD'),
      )(); // GOLD | MUTUAL_FUND | DEPOSIT | STOCK | PROPERTY | OTHER
  TextColumn get quantityLabel => text().withDefault(const Constant(''))();
  IntColumn get costBasis => integer().withDefault(const Constant(0))();
  IntColumn get currentValue => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class IncomeSources extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  TextColumn get incomeType => text()(); // FIXED | VARIABLE
  TextColumn get recurrence => text()(); // MONTHLY | WEEKLY | ONCE
  IntColumn get estimatedAmount => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@TableIndex(name: 'idx_income_entries_period', columns: {#householdId, #periodMonth})
class IncomeEntries extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get sourceId => text().nullable()();
  TextColumn get accountId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get incomeType => text()(); // FIXED | VARIABLE
  TextColumn get periodMonth => text()(); // YYYY-MM
  TextColumn get status => text().withDefault(const Constant('ESTIMATED'))();
  IntColumn get amount => integer()();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class BudgetCategories extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  IntColumn get priority => integer()(); // 1, 2, 3
  IntColumn get monthlyLimit => integer().withDefault(const Constant(0))();
  IntColumn get targetAmount => integer().withDefault(const Constant(0))();
  TextColumn get categoryKind =>
      text().withDefault(const Constant('EXPENSE'))(); // EXPENSE | SAVING_FUND | INSTALLMENT
  TextColumn get iconKey => text().withDefault(const Constant('wallet'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class BillTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get title => text()();
  IntColumn get estimatedAmount => integer().withDefault(const Constant(0))();
  TextColumn get billKind =>
      text().withDefault(const Constant('REGULAR'))(); // REGULAR | INSTALLMENT
  IntColumn get totalPayoffAmount => integer().nullable()();
  IntColumn get paidTotalAmount => integer().withDefault(const Constant(0))();
  TextColumn get scheduleType => text()(); // ONCE | WEEKLY | MONTHLY
  IntColumn get dueDay => integer().nullable()();
  IntColumn get dueWeekday => integer().nullable()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  IntColumn get reminderHour => integer().withDefault(const Constant(8))();
  IntColumn get reminderMinute => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@TableIndex(name: 'idx_bill_instances_status_due', columns: {#householdId, #status, #dueAt})
class BillInstances extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get templateId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get title => text()();
  IntColumn get estimatedAmount => integer().withDefault(const Constant(0))();
  TextColumn get periodKey => text()();
  DateTimeColumn get dueAt => dateTime()();
  TextColumn get status => text().withDefault(const Constant('UPCOMING'))();
  DateTimeColumn get snoozedUntil => dateTime().nullable()();
  TextColumn get paidTransactionId => text().nullable()();
  TextColumn get updatedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@TableIndex(name: 'idx_transactions_occurred', columns: {#householdId, #occurredAt})
class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get accountId => text().nullable()();
  TextColumn get toAccountId => text().nullable()();
  TextColumn get billInstanceId => text().nullable()();
  TextColumn get txType =>
      text().withDefault(const Constant('EXPENSE'))(); // EXPENSE | INCOME | TRANSFER | SAVING_IN
  IntColumn get amount => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get receiptPath => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get mutationId => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Achievements extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get periodType => text()(); // WEEKLY | MONTHLY
  TextColumn get periodKey => text()();
  TextColumn get code => text()();
  TextColumn get status => text().withDefault(const Constant('IN_PROGRESS'))();
  IntColumn get progressValue => integer().withDefault(const Constant(0))();
  IntColumn get targetValue => integer().withDefault(const Constant(1))();
  DateTimeColumn get achievedAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SyncOutbox extends Table {
  IntColumn get localSeq => integer().autoIncrement()();
  TextColumn get mutationId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // UPSERT | DELETE
  TextColumn get payloadJson => text()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class LocalMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Households,
    HouseholdMembers,
    FundingAccounts,
    AssetHoldings,
    IncomeSources,
    IncomeEntries,
    BudgetCategories,
    BillTemplates,
    BillInstances,
    Transactions,
    Achievements,
    SyncOutbox,
    LocalMeta,
  ],
  daos: [
    HouseholdDao,
    FinanceDao,
    BillDao,
    AchievementDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(fundingAccounts);
            await m.addColumn(incomeEntries, incomeEntries.accountId);
            await m.addColumn(budgetCategories, budgetCategories.categoryKind);
            await m.addColumn(billTemplates, billTemplates.billKind);
            await m.addColumn(billTemplates, billTemplates.totalPayoffAmount);
            await m.addColumn(billTemplates, billTemplates.paidTotalAmount);
            await m.addColumn(transactions, transactions.accountId);
            await m.addColumn(transactions, transactions.toAccountId);
            await m.addColumn(transactions, transactions.receiptPath);
          }
          if (from < 3) {
            await m.createTable(assetHoldings);
          }
          if (from < 4) {
            await m.addColumn(budgetCategories, budgetCategories.targetAmount);
          }
          if (from < 5) {
            await m.addColumn(fundingAccounts, fundingAccounts.openingBalance);
            await m.addColumn(fundingAccounts, fundingAccounts.balanceAsOf);
            // Anchor existing accounts at 1 second past their last updatedAt so
            // historical transactions stay in reports without re-mutating current balance.
            await customStatement(
              'UPDATE funding_accounts '
              'SET opening_balance = balance, '
              '    balance_as_of = COALESCE(updated_at, CAST(strftime(\'%s\', \'now\') AS INTEGER)) + 1',
            );
          }
        },
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'zaynaku_local',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }
}
