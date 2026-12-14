// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceDaoMixin on DatabaseAccessor<AppDatabase> {
  $FundingAccountsTable get fundingAccounts => attachedDatabase.fundingAccounts;
  $AssetHoldingsTable get assetHoldings => attachedDatabase.assetHoldings;
  $IncomeSourcesTable get incomeSources => attachedDatabase.incomeSources;
  $IncomeEntriesTable get incomeEntries => attachedDatabase.incomeEntries;
  $BudgetCategoriesTable get budgetCategories =>
      attachedDatabase.budgetCategories;
  $BillTemplatesTable get billTemplates => attachedDatabase.billTemplates;
  $TransactionsTable get transactions => attachedDatabase.transactions;
  $BillInstancesTable get billInstances => attachedDatabase.billInstances;
  $LocalMetaTable get localMeta => attachedDatabase.localMeta;
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  FinanceDaoManager get managers => FinanceDaoManager(this);
}

class FinanceDaoManager {
  final _$FinanceDaoMixin _db;
  FinanceDaoManager(this._db);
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
  $$TransactionsTableTableManager get transactions =>
      $$TransactionsTableTableManager(_db.attachedDatabase, _db.transactions);
  $$BillInstancesTableTableManager get billInstances =>
      $$BillInstancesTableTableManager(_db.attachedDatabase, _db.billInstances);
  $$LocalMetaTableTableManager get localMeta =>
      $$LocalMetaTableTableManager(_db.attachedDatabase, _db.localMeta);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
}
