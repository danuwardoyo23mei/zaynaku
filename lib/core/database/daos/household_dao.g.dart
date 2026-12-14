// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household_dao.dart';

// ignore_for_file: type=lint
mixin _$HouseholdDaoMixin on DatabaseAccessor<AppDatabase> {
  $HouseholdsTable get households => attachedDatabase.households;
  $HouseholdMembersTable get householdMembers =>
      attachedDatabase.householdMembers;
  $FundingAccountsTable get fundingAccounts => attachedDatabase.fundingAccounts;
  $AssetHoldingsTable get assetHoldings => attachedDatabase.assetHoldings;
  $IncomeSourcesTable get incomeSources => attachedDatabase.incomeSources;
  $IncomeEntriesTable get incomeEntries => attachedDatabase.incomeEntries;
  $BudgetCategoriesTable get budgetCategories =>
      attachedDatabase.budgetCategories;
  $BillTemplatesTable get billTemplates => attachedDatabase.billTemplates;
  $BillInstancesTable get billInstances => attachedDatabase.billInstances;
  $TransactionsTable get transactions => attachedDatabase.transactions;
  $AchievementsTable get achievements => attachedDatabase.achievements;
  $LocalMetaTable get localMeta => attachedDatabase.localMeta;
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  HouseholdDaoManager get managers => HouseholdDaoManager(this);
}

class HouseholdDaoManager {
  final _$HouseholdDaoMixin _db;
  HouseholdDaoManager(this._db);
  $$HouseholdsTableTableManager get households =>
      $$HouseholdsTableTableManager(_db.attachedDatabase, _db.households);
  $$HouseholdMembersTableTableManager get householdMembers =>
      $$HouseholdMembersTableTableManager(
          _db.attachedDatabase, _db.householdMembers);
  $$FundingAccountsTableTableManager get fundingAccounts =>
      $$FundingAccountsTableTableManager(
          _db.attachedDatabase, _db.fundingAccounts);
  $$AssetHoldingsTableTableManager get assetHoldings =>
      $$AssetHoldingsTableTableManager(_db.attachedDatabase, _db.assetHoldings);
  $$IncomeSourcesTableTableManager get incomeSources =>
      $$IncomeSourcesTableTableManager(_db.attachedDatabase, _db.incomeSources);
  $$IncomeEntriesTableTableManager get incomeEntries =>
      $$IncomeEntriesTableTableManager(_db.attachedDatabase, _db.incomeEntries);
  $$BudgetCategoriesTableTableManager get budgetCategories =>
      $$BudgetCategoriesTableTableManager(
          _db.attachedDatabase, _db.budgetCategories);
  $$BillTemplatesTableTableManager get billTemplates =>
      $$BillTemplatesTableTableManager(_db.attachedDatabase, _db.billTemplates);
  $$BillInstancesTableTableManager get billInstances =>
      $$BillInstancesTableTableManager(_db.attachedDatabase, _db.billInstances);
  $$TransactionsTableTableManager get transactions =>
      $$TransactionsTableTableManager(_db.attachedDatabase, _db.transactions);
  $$AchievementsTableTableManager get achievements =>
      $$AchievementsTableTableManager(_db.attachedDatabase, _db.achievements);
  $$LocalMetaTableTableManager get localMeta =>
      $$LocalMetaTableTableManager(_db.attachedDatabase, _db.localMeta);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
}
