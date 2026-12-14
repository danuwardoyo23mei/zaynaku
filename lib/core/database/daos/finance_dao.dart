import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../utils/period_helper.dart';
import '../app_database.dart';
import 'household_dao.dart';

part 'finance_dao.g.dart';

class CategorySpendingView {
  const CategorySpendingView({
    required this.category,
    required this.spent,
  });

  final BudgetCategory category;
  final int spent;
}

class TransactionWithCategory {
  const TransactionWithCategory({
    required this.transaction,
    this.category,
  });

  final Transaction transaction;
  final BudgetCategory? category;
}

@DriftAccessor(
  tables: [
    IncomeSources,
    IncomeEntries,
    BudgetCategories,
    Transactions,
    BillInstances,
    LocalMeta,
    SyncOutbox,
  ],
)
class FinanceDao extends DatabaseAccessor<AppDatabase> with _$FinanceDaoMixin {
  FinanceDao(super.db);

  static const _uuid = Uuid();

  // =========================================================================
  // INCOME SOURCES & ENTRIES (Pasti vs Tidak Pasti)
  // =========================================================================

  Stream<List<IncomeEntry>> watchIncomeEntries(
    String householdId,
    String periodMonth,
  ) {
    return (select(incomeEntries)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.periodMonth.equals(periodMonth) &
                t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  Stream<List<IncomeSource>> watchIncomeSources(String householdId) {
    return (select(incomeSources)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  Future<String> addIncomeEntry({
    required String householdId,
    required String title,
    required String incomeType, // FIXED | VARIABLE
    required String periodMonth,
    required int amount,
    required bool isReceived,
    String? sourceId,
    String? createdBy,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    final status = isReceived ? 'RECEIVED' : 'ESTIMATED';
    final receivedAt = isReceived ? now : null;

    await transaction(() async {
      await into(incomeEntries).insert(
        IncomeEntriesCompanion.insert(
          id: id,
          householdId: householdId,
          sourceId: Value(sourceId),
          title: title.trim(),
          incomeType: incomeType,
          periodMonth: periodMonth,
          status: Value(status),
          amount: amount,
          receivedAt: Value(receivedAt),
          createdBy: Value(createdBy),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _enqueueOutbox(
        entityType: 'income_entries',
        entityId: id,
        operation: 'UPSERT',
        payload: {
          'id': id,
          'household_id': householdId,
          'source_id': sourceId,
          'title': title.trim(),
          'income_type': incomeType,
          'period_month': periodMonth,
          'status': status,
          'amount': amount,
          'received_at': receivedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
      await _touchActivityDate(now);
    });

    return id;
  }

  Future<void> markIncomeReceived({
    required String entryId,
    int? actualAmount,
  }) async {
    final existing = await (select(incomeEntries)
          ..where((t) => t.id.equals(entryId)))
        .getSingleOrNull();
    if (existing == null) return;

    final now = DateTime.now().toUtc();
    final nextAmount = actualAmount ?? existing.amount;

    await transaction(() async {
      await (update(incomeEntries)..where((t) => t.id.equals(entryId))).write(
        IncomeEntriesCompanion(
          status: const Value('RECEIVED'),
          amount: Value(nextAmount),
          receivedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _enqueueOutbox(
        entityType: 'income_entries',
        entityId: entryId,
        operation: 'UPSERT',
        payload: {
          'id': existing.id,
          'household_id': existing.householdId,
          'source_id': existing.sourceId,
          'title': existing.title,
          'income_type': existing.incomeType,
          'period_month': existing.periodMonth,
          'status': 'RECEIVED',
          'amount': nextAmount,
          'received_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
      await _touchActivityDate(now);
    });
  }

  Future<void> deleteIncomeEntry(String entryId) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(incomeEntries)..where((t) => t.id.equals(entryId))).write(
        IncomeEntriesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await _enqueueOutbox(
        entityType: 'income_entries',
        entityId: entryId,
        operation: 'DELETE',
        payload: {
          'id': entryId,
          'deleted_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    });
  }

  // =========================================================================
  // PRIORITY BUDGET CATEGORIES
  // =========================================================================

  Stream<List<BudgetCategory>> watchBudgetCategories(String householdId) {
    return (select(budgetCategories)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.priority),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  /// Reactive SQL join computing spent amount per budget category in the period.
  Stream<List<CategorySpendingView>> watchCategorySpendingLive({
    required String householdId,
    required DateTime periodStart,
    required DateTime periodEndExclusive,
  }) {
    final query = customSelect(
      '''
      SELECT
        bc.id AS bc_id,
        bc.household_id AS bc_household_id,
        bc.name AS bc_name,
        bc.priority AS bc_priority,
        bc.monthly_limit AS bc_monthly_limit,
        bc.icon_key AS bc_icon_key,
        bc.sort_order AS bc_sort_order,
        bc.is_active AS bc_is_active,
        bc.created_at AS bc_created_at,
        bc.updated_at AS bc_updated_at,
        bc.deleted_at AS bc_deleted_at,
        COALESCE(SUM(t.amount), 0) AS total_spent
      FROM budget_categories bc
      LEFT JOIN transactions t
        ON t.category_id = bc.id
        AND t.household_id = bc.household_id
        AND t.tx_type = 'EXPENSE'
        AND t.deleted_at IS NULL
        AND t.occurred_at >= ?
        AND t.occurred_at < ?
      WHERE bc.household_id = ?
        AND bc.is_active = 1
        AND bc.deleted_at IS NULL
      GROUP BY bc.id
      ORDER BY bc.priority ASC, bc.sort_order ASC, bc.name ASC
      ''',
      variables: [
        Variable.withDateTime(periodStart.toUtc()),
        Variable.withDateTime(periodEndExclusive.toUtc()),
        Variable.withString(householdId),
      ],
      readsFrom: {budgetCategories, transactions},
    );

    return query.watch().map(
          (rows) => rows.map((row) {
            final category = BudgetCategory(
              id: row.read<String>('bc_id'),
              householdId: row.read<String>('bc_household_id'),
              name: row.read<String>('bc_name'),
              priority: row.read<int>('bc_priority'),
              monthlyLimit: row.read<int>('bc_monthly_limit'),
              iconKey: row.read<String>('bc_icon_key'),
              sortOrder: row.read<int>('bc_sort_order'),
              isActive: row.read<bool>('bc_is_active'),
              createdAt: row.read<DateTime>('bc_created_at'),
              updatedAt: row.read<DateTime>('bc_updated_at'),
              deletedAt: row.readNullable<DateTime>('bc_deleted_at'),
            );
            return CategorySpendingView(
              category: category,
              spent: row.read<int>('total_spent'),
            );
          }).toList(),
        );
  }

  Future<String> upsertBudgetCategory({
    String? id,
    required String householdId,
    required String name,
    required int priority,
    required int monthlyLimit,
    String iconKey = 'wallet',
  }) async {
    final targetId = id ?? _uuid.v4();
    final now = DateTime.now().toUtc();

    await transaction(() async {
      final existing = await (select(budgetCategories)
            ..where((t) => t.id.equals(targetId)))
          .getSingleOrNull();

      if (existing == null) {
        await into(budgetCategories).insert(
          BudgetCategoriesCompanion.insert(
            id: targetId,
            householdId: householdId,
            name: name.trim(),
            priority: priority.clamp(1, 3),
            monthlyLimit: Value(monthlyLimit),
            iconKey: Value(iconKey),
            sortOrder: const Value(99),
            isActive: const Value(true),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      } else {
        await (update(budgetCategories)..where((t) => t.id.equals(targetId)))
            .write(
          BudgetCategoriesCompanion(
            name: Value(name.trim()),
            priority: Value(priority.clamp(1, 3)),
            monthlyLimit: Value(monthlyLimit),
            iconKey: Value(iconKey),
            updatedAt: Value(now),
          ),
        );
      }

      await _enqueueOutbox(
        entityType: 'budget_categories',
        entityId: targetId,
        operation: 'UPSERT',
        payload: {
          'id': targetId,
          'household_id': householdId,
          'name': name.trim(),
          'priority': priority.clamp(1, 3),
          'monthly_limit': monthlyLimit,
          'icon_key': iconKey,
          'is_active': true,
          'updated_at': now.toIso8601String(),
        },
      );
    });

    return targetId;
  }

  // =========================================================================
  // TRANSACTIONS (Quick Input < 5 detik + Reactive List)
  // =========================================================================

  Stream<List<TransactionWithCategory>> watchRecentTransactions({
    required String householdId,
    int limit = 25,
  }) {
    final query = (select(transactions)
          ..where(
            (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
          ..limit(limit))
        .join([
      leftOuterJoin(
        budgetCategories,
        budgetCategories.id.equalsExp(transactions.categoryId),
      ),
    ]);

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => TransactionWithCategory(
                  transaction: row.readTable(transactions),
                  category: row.readTableOrNull(budgetCategories),
                ),
              )
              .toList(),
        );
  }

  Future<String> addTransaction({
    required String householdId,
    required String txType, // EXPENSE | INCOME | TRANSFER
    required int amount,
    String? categoryId,
    String? billInstanceId,
    String note = '',
    DateTime? occurredAt,
    String? createdBy,
  }) async {
    final id = _uuid.v4();
    final mutationId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final txTime = (occurredAt ?? DateTime.now()).toUtc();

    await transaction(() async {
      await into(transactions).insert(
        TransactionsCompanion.insert(
          id: id,
          householdId: householdId,
          categoryId: Value(categoryId),
          billInstanceId: Value(billInstanceId),
          txType: Value(txType),
          amount: amount,
          note: Value(note.trim()),
          occurredAt: txTime,
          mutationId: Value(mutationId),
          createdBy: Value(createdBy),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      // If this transaction comes from a bill notification, mark the bill PAID atomically.
      if (billInstanceId != null && billInstanceId.isNotEmpty) {
        await (update(billInstances)..where((b) => b.id.equals(billInstanceId)))
            .write(
          BillInstancesCompanion(
            status: const Value('PAID'),
            paidTransactionId: Value(id),
            updatedBy: Value(createdBy),
            updatedAt: Value(now),
          ),
        );
      }

      // If this is quick-input INCOME, also mirror a RECEIVED income entry so reports stay unified.
      if (txType == 'INCOME') {
        final periodMonth = PeriodHelper.currentPeriodMonth(now: txTime.toLocal());
        final incomeId = _uuid.v4();
        await into(incomeEntries).insert(
          IncomeEntriesCompanion.insert(
            id: incomeId,
            householdId: householdId,
            title: note.trim().isEmpty ? 'Pemasukan Tambahan' : note.trim(),
            incomeType: 'VARIABLE',
            periodMonth: periodMonth,
            status: const Value('RECEIVED'),
            amount: amount,
            receivedAt: Value(txTime),
            createdBy: Value(createdBy),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      }

      await _enqueueOutbox(
        entityType: 'transactions',
        entityId: id,
        operation: 'UPSERT',
        mutationId: mutationId,
        payload: {
          'id': id,
          'household_id': householdId,
          'category_id': categoryId,
          'bill_instance_id': billInstanceId,
          'tx_type': txType,
          'amount': amount,
          'note': note.trim(),
          'occurred_at': txTime.toIso8601String(),
          'mutation_id': mutationId,
          'updated_at': now.toIso8601String(),
        },
      );

      await _touchActivityDate(now);
    });

    return id;
  }

  /// Marks today as "Nihil Pengeluaran" so discipline streaks stay active without dummy transactions.
  Future<void> recordNihilSpendingToday({DateTime? now}) async {
    final target = now ?? DateTime.now();
    final todayKey = PeriodHelper.dateKey(target);

    final existingRow = await (select(localMeta)
          ..where((t) => t.key.equals(HouseholdDao.metaNihilDates)))
        .getSingleOrNull();
    final existingSet = (existingRow?.value ?? '')
        .split(',')
        .where((s) => s.trim().isNotEmpty)
        .toSet();
    existingSet.add(todayKey);
    final sorted = existingSet.toList()..sort();
    final trimmed =
        sorted.length > 60 ? sorted.sublist(sorted.length - 60) : sorted;

    await transaction(() async {
      await into(localMeta).insertOnConflictUpdate(
        LocalMetaCompanion.insert(
          key: HouseholdDao.metaLastNihilDate,
          value: todayKey,
          updatedAt: Value(target.toUtc()),
        ),
      );
      await into(localMeta).insertOnConflictUpdate(
        LocalMetaCompanion.insert(
          key: HouseholdDao.metaNihilDates,
          value: trimmed.join(','),
          updatedAt: Value(target.toUtc()),
        ),
      );
      await _touchActivityDate(target.toUtc());
    });
  }

  /// Watches distinct local `yyyy-MM-dd` activity keys (transactions + nihil days).
  Stream<Set<String>> watchActivityDateKeys({
    required String householdId,
    required DateTime startLocal,
    required DateTime endExclusiveLocal,
  }) {
    final txStream = (select(transactions)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.deletedAt.isNull() &
                t.occurredAt.isBiggerOrEqualValue(startLocal.toUtc()) &
                t.occurredAt.isSmallerThanValue(endExclusiveLocal.toUtc()),
          ))
        .watch();

    final nihilStream = (select(localMeta)
          ..where((t) => t.key.equals(HouseholdDao.metaNihilDates)))
        .watchSingleOrNull();

    return txStream.asyncMap((txs) async {
      final nihilRow = await nihilStream.first;
      final keys = <String>{};
      for (final tx in txs) {
        keys.add(PeriodHelper.dateKey(tx.occurredAt.toLocal()));
      }
      final nihilList = (nihilRow?.value ?? '')
          .split(',')
          .where((s) => s.trim().isNotEmpty);
      keys.addAll(nihilList);
      return keys;
    });
  }

  // =========================================================================
  // SYNC OUTBOX HELPERS
  // =========================================================================

  Stream<int> watchPendingOutboxCount() {
    final countExp = syncOutbox.localSeq.count();
    final query = selectOnly(syncOutbox)..addColumns([countExp]);
    return query.watchSingle().map((row) => row.read(countExp) ?? 0);
  }

  Future<List<SyncOutboxData>> getPendingOutboxBatch({int limit = 25}) {
    return (select(syncOutbox)
          ..orderBy([(t) => OrderingTerm.asc(t.localSeq)])
          ..limit(limit))
        .get();
  }

  Future<void> markOutboxItemSynced(int localSeq) async {
    await (delete(syncOutbox)..where((t) => t.localSeq.equals(localSeq))).go();
  }

  Future<void> incrementOutboxRetry(int localSeq) async {
    final row = await (select(syncOutbox)
          ..where((t) => t.localSeq.equals(localSeq)))
        .getSingleOrNull();
    if (row == null) return;
    await (update(syncOutbox)..where((t) => t.localSeq.equals(localSeq))).write(
      SyncOutboxCompanion(retryCount: Value(row.retryCount + 1)),
    );
  }

  Future<void> _enqueueOutbox({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    String? mutationId,
  }) async {
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        mutationId: mutationId ?? _uuid.v4(),
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        payloadJson: jsonEncode(payload),
      ),
    );
  }

  Future<void> _touchActivityDate(DateTime utcNow) async {
    await into(localMeta).insertOnConflictUpdate(
      LocalMetaCompanion.insert(
        key: HouseholdDao.metaLastActivityDate,
        value: utcNow.toIso8601String(),
        updatedAt: Value(utcNow),
      ),
    );
  }
}
