// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bill_dao.dart';

// ignore_for_file: type=lint
mixin _$BillDaoMixin on DatabaseAccessor<AppDatabase> {
  $BillTemplatesTable get billTemplates => attachedDatabase.billTemplates;
  $BillInstancesTable get billInstances => attachedDatabase.billInstances;
  $BudgetCategoriesTable get budgetCategories =>
      attachedDatabase.budgetCategories;
  $TransactionsTable get transactions => attachedDatabase.transactions;
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  BillDaoManager get managers => BillDaoManager(this);
}

class BillDaoManager {
  final _$BillDaoMixin _db;
  BillDaoManager(this._db);
  $$BillTemplatesTableTableManager get billTemplates =>
      $$BillTemplatesTableTableManager(_db.attachedDatabase, _db.billTemplates);
  $$BillInstancesTableTableManager get billInstances =>
      $$BillInstancesTableTableManager(_db.attachedDatabase, _db.billInstances);
  $$BudgetCategoriesTableTableManager get budgetCategories =>
      $$BudgetCategoriesTableTableManager(
          _db.attachedDatabase, _db.budgetCategories);
  $$TransactionsTableTableManager get transactions =>
      $$TransactionsTableTableManager(_db.attachedDatabase, _db.transactions);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
}
