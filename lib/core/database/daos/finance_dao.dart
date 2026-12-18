import 'dart:convert';
import 'dart:io';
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
    this.savedInPeriod = 0,
    this.accountSpent,
  });

  final BudgetCategory category;
  final int spent;
  final int savedInPeriod;
  final int? accountSpent;

  /// Expense outflow impacting monthly cashflow (excludes SAVING_FUND drawdowns
  /// that have no funding account so `- Pakai` from collected savings doesn't double-count).
  int get cashflowSpent => accountSpent ?? spent;

  /// Combined monthly realization (EXPENSE + SAVING_IN).
  int get totalRealized => cashflowSpent + savedInPeriod;
}

class SavingFundView {
  const SavingFundView({
    required this.category,
    required this.totalCollected,
    required this.totalSpent,
    required this.periodCollected,
    required this.periodSpent,
  });

  final BudgetCategory category;
  final int totalCollected;
  final int totalSpent;
  final int periodCollected;
  final int periodSpent;

  int get availableBalance => totalCollected - totalSpent;
}

class TransactionWithCategory {
  const TransactionWithCategory({
    required this.transaction,
    this.category,
    this.account,
    this.toAccount,
  });

  final Transaction transaction;
  final BudgetCategory? category;
  final FundingAccount? account;
  final FundingAccount? toAccount;
}

@DriftAccessor(
  tables: [
    FundingAccounts,
    AssetHoldings,
    IncomeSources,
    IncomeEntries,
    BudgetCategories,
    BillTemplates,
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
  // FUNDING ACCOUNTS (Tunai, E-Wallet, Rekening - Adjustable)
  // =========================================================================

  Stream<List<FundingAccount>> watchFundingAccounts(String householdId) {
    return (select(fundingAccounts)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Future<String> upsertFundingAccount({
    String? id,
    required String householdId,
    required String name,
    required String accountType, // CASH | EWALLET | BANK
    String purpose = '',
    int? balance,
    String? iconKey,
    int? sortOrder,
  }) async {
    final targetId = id ?? _uuid.v4();
    final now = DateTime.now().toUtc();
    final resolvedIcon = iconKey ??
        switch (accountType) {
          'BANK' => 'account_balance',
          'EWALLET' => 'smartphone',
          _ => 'payments',
        };

    await transaction(() async {
      final existing = await (select(fundingAccounts)
            ..where((t) => t.id.equals(targetId)))
          .getSingleOrNull();

      final nextBalance = balance ?? existing?.balance ?? 0;

      if (existing == null) {
        await into(fundingAccounts).insert(
          FundingAccountsCompanion.insert(
            id: targetId,
            householdId: householdId,
            name: name.trim(),
            accountType: Value(accountType),
            purpose: Value(purpose.trim()),
            balance: Value(nextBalance),
            iconKey: Value(resolvedIcon),
            sortOrder: Value(sortOrder ?? 99),
            isActive: const Value(true),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      } else {
        await (update(fundingAccounts)..where((t) => t.id.equals(targetId)))
            .write(
          FundingAccountsCompanion(
            name: Value(name.trim()),
            accountType: Value(accountType),
            purpose: Value(purpose.trim()),
            balance: Value(nextBalance),
            iconKey: Value(resolvedIcon),
            updatedAt: Value(now),
          ),
        );
      }

      await _enqueueOutbox(
        entityType: 'funding_accounts',
        entityId: targetId,
        operation: 'UPSERT',
        payload: {
          'id': targetId,
          'household_id': householdId,
          'name': name.trim(),
          'account_type': accountType,
          'purpose': purpose.trim(),
          'balance': nextBalance,
          'icon_key': resolvedIcon,
          'is_active': true,
          'updated_at': now.toIso8601String(),
        },
      );
    });

    return targetId;
  }

  Future<void> deleteFundingAccount(String accountId) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(fundingAccounts)..where((t) => t.id.equals(accountId)))
          .write(
        FundingAccountsCompanion(
          isActive: const Value(false),
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await _enqueueOutbox(
        entityType: 'funding_accounts',
        entityId: accountId,
        operation: 'DELETE',
        payload: {
          'id': accountId,
          'is_active': false,
          'deleted_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    });
  }

  Future<void> _adjustAccountBalance(String? accountId, int delta, DateTime now) async {
    if (accountId == null || accountId.isEmpty || delta == 0) return;
    final acc = await (select(fundingAccounts)
          ..where((t) => t.id.equals(accountId)))
        .getSingleOrNull();
    if (acc == null) return;
    final nextBalance = acc.balance + delta;
    await (update(fundingAccounts)..where((t) => t.id.equals(accountId))).write(
      FundingAccountsCompanion(
        balance: Value(nextBalance),
        updatedAt: Value(now),
      ),
    );
    await _enqueueOutbox(
      entityType: 'funding_accounts',
      entityId: acc.id,
      operation: 'UPSERT',
      payload: {
        'id': acc.id,
        'household_id': acc.householdId,
        'name': acc.name,
        'account_type': acc.accountType,
        'purpose': acc.purpose,
        'balance': nextBalance,
        'icon_key': acc.iconKey,
        'is_active': acc.isActive,
        'updated_at': now.toIso8601String(),
      },
    );
  }

  // =========================================================================
  // ASSET & INVESTMENT HOLDINGS (Pantau Aset & Kekayaan Bersih)
  // =========================================================================

  Stream<List<AssetHolding>> watchAssetHoldings(String householdId) {
    return (select(assetHoldings)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.currentValue),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Future<String> upsertAssetHolding({
    String? id,
    required String householdId,
    required String name,
    required String assetType,
    String quantityLabel = '',
    required int costBasis,
    required int currentValue,
    String notes = '',
  }) async {
    final targetId = id ?? _uuid.v4();
    final now = DateTime.now().toUtc();

    await transaction(() async {
      final existing = await (select(assetHoldings)
            ..where((t) => t.id.equals(targetId)))
          .getSingleOrNull();

      if (existing == null) {
        await into(assetHoldings).insert(
          AssetHoldingsCompanion.insert(
            id: targetId,
            householdId: householdId,
            name: name.trim(),
            assetType: Value(assetType),
            quantityLabel: Value(quantityLabel.trim()),
            costBasis: Value(costBasis),
            currentValue: Value(currentValue),
            notes: Value(notes.trim()),
            isActive: const Value(true),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      } else {
        await (update(assetHoldings)..where((t) => t.id.equals(targetId))).write(
          AssetHoldingsCompanion(
            name: Value(name.trim()),
            assetType: Value(assetType),
            quantityLabel: Value(quantityLabel.trim()),
            costBasis: Value(costBasis),
            currentValue: Value(currentValue),
            notes: Value(notes.trim()),
            updatedAt: Value(now),
          ),
        );
      }

      await _enqueueOutbox(
        entityType: 'asset_holdings',
        entityId: targetId,
        operation: 'UPSERT',
        payload: {
          'id': targetId,
          'household_id': householdId,
          'name': name.trim(),
          'asset_type': assetType,
          'quantity_label': quantityLabel.trim(),
          'cost_basis': costBasis,
          'current_value': currentValue,
          'notes': notes.trim(),
          'is_active': true,
          'updated_at': now.toIso8601String(),
        },
      );
    });

    return targetId;
  }

  /// Adds capital/top-up to an asset, optionally deducting from a FundingAccount
  /// and logging an `INVEST_IN` transaction for auditability.
  Future<void> addAssetContribution({
    required String assetId,
    required int amount,
    String? sourceAccountId,
    String? note,
    String? createdBy,
  }) async {
    if (amount <= 0) return;
    final asset = await (select(assetHoldings)
          ..where((t) => t.id.equals(assetId)))
        .getSingleOrNull();
    if (asset == null) return;

    final now = DateTime.now().toUtc();
    final txId = _uuid.v4();
    final mutationId = _uuid.v4();
    final nextCost = asset.costBasis + amount;
    final nextValue = asset.currentValue + amount;

    await transaction(() async {
      await (update(assetHoldings)..where((t) => t.id.equals(assetId))).write(
        AssetHoldingsCompanion(
          costBasis: Value(nextCost),
          currentValue: Value(nextValue),
          updatedAt: Value(now),
        ),
      );

      if (sourceAccountId != null && sourceAccountId.isNotEmpty) {
        await _adjustAccountBalance(sourceAccountId, -amount, now);
      }

      final txNote = (note != null && note.trim().isNotEmpty)
          ? note.trim()
          : 'Alokasi ${asset.name}';

      await into(transactions).insert(
        TransactionsCompanion.insert(
          id: txId,
          householdId: asset.householdId,
          accountId: Value(sourceAccountId),
          txType: const Value('INVEST_IN'),
          amount: amount,
          note: Value(txNote),
          occurredAt: now,
          mutationId: Value(mutationId),
          createdBy: Value(createdBy),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _enqueueOutbox(
        entityType: 'asset_holdings',
        entityId: asset.id,
        operation: 'UPSERT',
        payload: {
          'id': asset.id,
          'household_id': asset.householdId,
          'name': asset.name,
          'asset_type': asset.assetType,
          'quantity_label': asset.quantityLabel,
          'cost_basis': nextCost,
          'current_value': nextValue,
          'notes': asset.notes,
          'is_active': asset.isActive,
          'updated_at': now.toIso8601String(),
        },
      );

      await _enqueueOutbox(
        entityType: 'transactions',
        entityId: txId,
        operation: 'UPSERT',
        mutationId: mutationId,
        payload: {
          'id': txId,
          'household_id': asset.householdId,
          'account_id': sourceAccountId,
          'tx_type': 'INVEST_IN',
          'amount': amount,
          'note': txNote,
          'occurred_at': now.toIso8601String(),
          'mutation_id': mutationId,
          'updated_at': now.toIso8601String(),
        },
      );

      await _touchActivityDate(now);
    });
  }

  Future<void> updateAssetValuation({
    required String assetId,
    required int newCurrentValue,
    String? newQuantityLabel,
  }) async {
    final asset = await (select(assetHoldings)
          ..where((t) => t.id.equals(assetId)))
        .getSingleOrNull();
    if (asset == null) return;

    final now = DateTime.now().toUtc();
    final qty = newQuantityLabel?.trim() ?? asset.quantityLabel;

    await transaction(() async {
      await (update(assetHoldings)..where((t) => t.id.equals(assetId))).write(
        AssetHoldingsCompanion(
          currentValue: Value(newCurrentValue),
          quantityLabel: Value(qty),
          updatedAt: Value(now),
        ),
      );
      await _enqueueOutbox(
        entityType: 'asset_holdings',
        entityId: asset.id,
        operation: 'UPSERT',
        payload: {
          'id': asset.id,
          'household_id': asset.householdId,
          'name': asset.name,
          'asset_type': asset.assetType,
          'quantity_label': qty,
          'cost_basis': asset.costBasis,
          'current_value': newCurrentValue,
          'notes': asset.notes,
          'is_active': asset.isActive,
          'updated_at': now.toIso8601String(),
        },
      );
    });
  }

  Future<void> deleteAssetHolding(String assetId) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(assetHoldings)..where((t) => t.id.equals(assetId))).write(
        AssetHoldingsCompanion(
          isActive: const Value(false),
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await _enqueueOutbox(
        entityType: 'asset_holdings',
        entityId: assetId,
        operation: 'DELETE',
        payload: {
          'id': assetId,
          'is_active': false,
          'deleted_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    });
  }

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
    String? accountId,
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
          accountId: Value(accountId),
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

      if (isReceived && accountId != null && accountId.isNotEmpty) {
        await _adjustAccountBalance(accountId, amount, now);
      }

      await _enqueueOutbox(
        entityType: 'income_entries',
        entityId: id,
        operation: 'UPSERT',
        payload: {
          'id': id,
          'household_id': householdId,
          'source_id': sourceId,
          'account_id': accountId,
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
    String? accountId,
  }) async {
    final existing = await (select(incomeEntries)
          ..where((t) => t.id.equals(entryId)))
        .getSingleOrNull();
    if (existing == null) return;

    final now = DateTime.now().toUtc();
    final nextAmount = actualAmount ?? existing.amount;
    final targetAccountId = accountId ?? existing.accountId;

    await transaction(() async {
      await (update(incomeEntries)..where((t) => t.id.equals(entryId))).write(
        IncomeEntriesCompanion(
          status: const Value('RECEIVED'),
          amount: Value(nextAmount),
          accountId: Value(targetAccountId),
          receivedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      if (existing.status != 'RECEIVED' &&
          targetAccountId != null &&
          targetAccountId.isNotEmpty) {
        await _adjustAccountBalance(targetAccountId, nextAmount, now);
      }

      await _enqueueOutbox(
        entityType: 'income_entries',
        entityId: entryId,
        operation: 'UPSERT',
        payload: {
          'id': existing.id,
          'household_id': existing.householdId,
          'source_id': existing.sourceId,
          'account_id': targetAccountId,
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

  Future<void> updateIncomeEntry({
    required String entryId,
    required String title,
    required String incomeType, // FIXED | VARIABLE
    required int amount,
    required bool isReceived,
    String? accountId,
  }) async {
    final existing = await (select(incomeEntries)
          ..where((t) => t.id.equals(entryId)))
        .getSingleOrNull();
    if (existing == null || existing.deletedAt != null) return;

    final now = DateTime.now().toUtc();
    final nextStatus = isReceived ? 'RECEIVED' : 'ESTIMATED';
    final nextReceivedAt = isReceived ? (existing.receivedAt ?? now) : null;
    final cleanTitle = title.trim();

    await transaction(() async {
      final wasReceived = existing.status == 'RECEIVED';
      final oldAcc = existing.accountId;
      final newAcc = (accountId != null && accountId.isNotEmpty) ? accountId : null;

      if (wasReceived && isReceived && oldAcc == newAcc) {
        if (newAcc != null) {
          await _adjustAccountBalance(newAcc, amount - existing.amount, now);
        }
      } else {
        if (wasReceived && oldAcc != null && oldAcc.isNotEmpty) {
          await _adjustAccountBalance(oldAcc, -existing.amount, now);
        }
        if (isReceived && newAcc != null) {
          await _adjustAccountBalance(newAcc, amount, now);
        }
      }

      await (update(incomeEntries)..where((t) => t.id.equals(entryId))).write(
        IncomeEntriesCompanion(
          title: Value(cleanTitle),
          incomeType: Value(incomeType),
          status: Value(nextStatus),
          amount: Value(amount),
          accountId: Value(newAcc),
          receivedAt: Value(nextReceivedAt),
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
          'account_id': newAcc,
          'title': cleanTitle,
          'income_type': incomeType,
          'period_month': existing.periodMonth,
          'status': nextStatus,
          'amount': amount,
          'received_at': nextReceivedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
      // Keep any mirrored INCOME transaction in sync with edited IncomeEntry.
      final mirroredTx = await _findMirroredIncomeTransaction(existing);
      if (mirroredTx != null) {
        if (isReceived) {
          await (update(transactions)..where((t) => t.id.equals(mirroredTx.id)))
              .write(
            TransactionsCompanion(
              accountId: Value(newAcc),
              amount: Value(amount),
              note: Value(cleanTitle),
              updatedAt: Value(now),
            ),
          );
          await _enqueueOutbox(
            entityType: 'transactions',
            entityId: mirroredTx.id,
            operation: 'UPSERT',
            payload: {
              'id': mirroredTx.id,
              'household_id': mirroredTx.householdId,
              'category_id': mirroredTx.categoryId,
              'account_id': newAcc,
              'to_account_id': mirroredTx.toAccountId,
              'bill_instance_id': mirroredTx.billInstanceId,
              'tx_type': mirroredTx.txType,
              'amount': amount,
              'note': cleanTitle,
              'occurred_at': mirroredTx.occurredAt.toIso8601String(),
              'mutation_id': mirroredTx.mutationId ?? _uuid.v4(),
              'updated_at': now.toIso8601String(),
            },
          );
        } else {
          await (update(transactions)..where((t) => t.id.equals(mirroredTx.id)))
              .write(
            TransactionsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
          await _enqueueOutbox(
            entityType: 'transactions',
            entityId: mirroredTx.id,
            operation: 'DELETE',
            payload: {
              'id': mirroredTx.id,
              'deleted_at': now.toIso8601String(),
              'updated_at': now.toIso8601String(),
            },
          );
        }
      }

      await _touchActivityDate(now);
    });
  }

  Future<void> deleteIncomeEntry(String entryId) async {
    final existing = await (select(incomeEntries)
          ..where((t) => t.id.equals(entryId)))
        .getSingleOrNull();
    if (existing == null || existing.deletedAt != null) return;

    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(incomeEntries)..where((t) => t.id.equals(entryId))).write(
        IncomeEntriesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      if (existing.status == 'RECEIVED' &&
          existing.accountId != null &&
          existing.accountId!.isNotEmpty) {
        await _adjustAccountBalance(existing.accountId, -existing.amount, now);
      }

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

      // Soft-delete any mirrored INCOME transaction so saldo & daftar transaksi stay in sync.
      final mirroredTx = await _findMirroredIncomeTransaction(existing);
      if (mirroredTx != null) {
        await (update(transactions)..where((t) => t.id.equals(mirroredTx.id)))
            .write(
          TransactionsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
        await _enqueueOutbox(
          entityType: 'transactions',
          entityId: mirroredTx.id,
          operation: 'DELETE',
          payload: {
            'id': mirroredTx.id,
            'deleted_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          },
        );
      }
    });
  }

  // =========================================================================
  // PRIORITY BUDGET CATEGORIES & SAVING FUNDS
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

  /// Reactive SQL join computing spent & saving deposit amounts per budget category in the period.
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
        bc.target_amount AS bc_target_amount,
        bc.category_kind AS bc_category_kind,
        bc.icon_key AS bc_icon_key,
        bc.sort_order AS bc_sort_order,
        bc.is_active AS bc_is_active,
        bc.created_at AS bc_created_at,
        bc.updated_at AS bc_updated_at,
        bc.deleted_at AS bc_deleted_at,
        COALESCE(SUM(CASE WHEN t.tx_type = 'EXPENSE' THEN t.amount ELSE 0 END), 0) AS total_spent,
        COALESCE(SUM(CASE WHEN t.tx_type = 'EXPENSE' AND (bc.category_kind != 'SAVING_FUND' OR (t.account_id IS NOT NULL AND t.account_id != '')) THEN t.amount ELSE 0 END), 0) AS total_account_spent,
        COALESCE(SUM(CASE WHEN t.tx_type = 'SAVING_IN' THEN t.amount ELSE 0 END), 0) AS total_saved
      FROM budget_categories bc
      LEFT JOIN transactions t
        ON t.category_id = bc.id
        AND t.household_id = bc.household_id
        AND t.tx_type IN ('EXPENSE', 'SAVING_IN')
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
            final category = _readBudgetCategory(row);
            return CategorySpendingView(
              category: category,
              spent: row.read<int>('total_spent'),
              savedInPeriod: row.read<int>('total_saved'),
              accountSpent: row.read<int>('total_account_spent'),
            );
          }).toList(),
        );
  }

  /// Watches period EXPENSE transactions that are not linked to any FundingAccount
  /// (excluding SAVING_FUND drawdowns which already deducted funds on SAVING_IN).
  Stream<int> watchUnlinkedExpenseTotal({
    required String householdId,
    required DateTime periodStart,
    required DateTime periodEndExclusive,
  }) {
    final query = customSelect(
      '''
      SELECT COALESCE(SUM(t.amount), 0) AS total
      FROM transactions t
      LEFT JOIN budget_categories bc ON bc.id = t.category_id
      WHERE t.household_id = ?
        AND t.tx_type = 'EXPENSE'
        AND t.deleted_at IS NULL
        AND t.occurred_at >= ?
        AND t.occurred_at < ?
        AND (t.account_id IS NULL OR t.account_id = '')
        AND (bc.category_kind IS NULL OR bc.category_kind != 'SAVING_FUND')
      ''',
      variables: [
        Variable.withString(householdId),
        Variable.withDateTime(periodStart.toUtc()),
        Variable.withDateTime(periodEndExclusive.toUtc()),
      ],
      readsFrom: {transactions, budgetCategories},
    );

    return query.watchSingle().map((row) => row.read<int>('total'));
  }

  /// Monitors cumulative collected vs spent for SAVING_FUND categories (Tabungan, Dana Pendidikan, dll).
  Stream<List<SavingFundView>> watchSavingFundsLive({
    required String householdId,
    required DateTime periodStart,
    required DateTime periodEndExclusive,
  }) {
    final startUtc = periodStart.toUtc();
    final endUtc = periodEndExclusive.toUtc();

    final query = customSelect(
      '''
      SELECT
        bc.id AS bc_id,
        bc.household_id AS bc_household_id,
        bc.name AS bc_name,
        bc.priority AS bc_priority,
        bc.monthly_limit AS bc_monthly_limit,
        bc.target_amount AS bc_target_amount,
        bc.category_kind AS bc_category_kind,
        bc.icon_key AS bc_icon_key,
        bc.sort_order AS bc_sort_order,
        bc.is_active AS bc_is_active,
        bc.created_at AS bc_created_at,
        bc.updated_at AS bc_updated_at,
        bc.deleted_at AS bc_deleted_at,
        COALESCE(SUM(CASE WHEN t.tx_type = 'SAVING_IN' THEN t.amount ELSE 0 END), 0) AS total_collected,
        COALESCE(SUM(CASE WHEN t.tx_type = 'EXPENSE' THEN t.amount ELSE 0 END), 0) AS total_spent,
        COALESCE(SUM(CASE WHEN t.tx_type = 'SAVING_IN' AND t.occurred_at >= ? AND t.occurred_at < ? THEN t.amount ELSE 0 END), 0) AS period_collected,
        COALESCE(SUM(CASE WHEN t.tx_type = 'EXPENSE' AND t.occurred_at >= ? AND t.occurred_at < ? THEN t.amount ELSE 0 END), 0) AS period_spent
      FROM budget_categories bc
      LEFT JOIN transactions t
        ON t.category_id = bc.id
        AND t.household_id = bc.household_id
        AND t.deleted_at IS NULL
      WHERE bc.household_id = ?
        AND bc.is_active = 1
        AND bc.deleted_at IS NULL
        AND bc.category_kind = 'SAVING_FUND'
      GROUP BY bc.id
      ORDER BY bc.priority ASC, bc.sort_order ASC, bc.name ASC
      ''',
      variables: [
        Variable.withDateTime(startUtc),
        Variable.withDateTime(endUtc),
        Variable.withDateTime(startUtc),
        Variable.withDateTime(endUtc),
        Variable.withString(householdId),
      ],
      readsFrom: {budgetCategories, transactions},
    );

    return query.watch().map(
          (rows) => rows.map((row) {
            return SavingFundView(
              category: _readBudgetCategory(row),
              totalCollected: row.read<int>('total_collected'),
              totalSpent: row.read<int>('total_spent'),
              periodCollected: row.read<int>('period_collected'),
              periodSpent: row.read<int>('period_spent'),
            );
          }).toList(),
        );
  }

  BudgetCategory _readBudgetCategory(QueryRow row) {
    return BudgetCategory(
      id: row.read<String>('bc_id'),
      householdId: row.read<String>('bc_household_id'),
      name: row.read<String>('bc_name'),
      priority: row.read<int>('bc_priority'),
      monthlyLimit: row.read<int>('bc_monthly_limit'),
      targetAmount: row.read<int>('bc_target_amount'),
      categoryKind: row.read<String>('bc_category_kind'),
      iconKey: row.read<String>('bc_icon_key'),
      sortOrder: row.read<int>('bc_sort_order'),
      isActive: row.read<bool>('bc_is_active'),
      createdAt: row.read<DateTime>('bc_created_at'),
      updatedAt: row.read<DateTime>('bc_updated_at'),
      deletedAt: row.readNullable<DateTime>('bc_deleted_at'),
    );
  }

  Future<String> upsertBudgetCategory({
    String? id,
    required String householdId,
    required String name,
    required int priority,
    required int monthlyLimit,
    int targetAmount = 0,
    String categoryKind = 'EXPENSE',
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
            targetAmount: Value(targetAmount),
            categoryKind: Value(categoryKind),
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
            targetAmount: Value(targetAmount),
            categoryKind: Value(categoryKind),
            iconKey: Value(iconKey),
            updatedAt: Value(now),
          ),
        );
      }

      final nextSortOrder = existing?.sortOrder ?? 99;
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
          'target_amount': targetAmount,
          'category_kind': categoryKind,
          'icon_key': iconKey,
          'sort_order': nextSortOrder,
          'is_active': true,
          'updated_at': now.toIso8601String(),
        },
      );
    });

    return targetId;
  }

  Future<void> deleteBudgetCategory(String categoryId) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(budgetCategories)..where((t) => t.id.equals(categoryId)))
          .write(
        BudgetCategoriesCompanion(
          isActive: const Value(false),
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      await _enqueueOutbox(
        entityType: 'budget_categories',
        entityId: categoryId,
        operation: 'DELETE',
        payload: {
          'id': categoryId,
          'is_active': false,
          'deleted_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    });
  }

  // =========================================================================
  // TRANSACTIONS (Quick Input + Receipt + Funding Accounts + Full History)
  // =========================================================================

  Stream<List<TransactionWithCategory>> watchRecentTransactions({
    required String householdId,
    int limit = 25,
  }) {
    final toAcc = alias(fundingAccounts, 'to_acc');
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
      leftOuterJoin(
        fundingAccounts,
        fundingAccounts.id.equalsExp(transactions.accountId),
      ),
      leftOuterJoin(
        toAcc,
        toAcc.id.equalsExp(transactions.toAccountId),
      ),
    ]);

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => TransactionWithCategory(
                  transaction: row.readTable(transactions),
                  category: row.readTableOrNull(budgetCategories),
                  account: row.readTableOrNull(fundingAccounts),
                  toAccount: row.readTableOrNull(toAcc),
                ),
              )
              .toList(),
        );
  }

  Stream<List<TransactionWithCategory>> watchAllTransactions({
    required String householdId,
  }) {
    final toAcc = alias(fundingAccounts, 'to_acc_all');
    final query = (select(transactions)
          ..where(
            (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .join([
      leftOuterJoin(
        budgetCategories,
        budgetCategories.id.equalsExp(transactions.categoryId),
      ),
      leftOuterJoin(
        fundingAccounts,
        fundingAccounts.id.equalsExp(transactions.accountId),
      ),
      leftOuterJoin(
        toAcc,
        toAcc.id.equalsExp(transactions.toAccountId),
      ),
    ]);

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => TransactionWithCategory(
                  transaction: row.readTable(transactions),
                  category: row.readTableOrNull(budgetCategories),
                  account: row.readTableOrNull(fundingAccounts),
                  toAccount: row.readTableOrNull(toAcc),
                ),
              )
              .toList(),
        );
  }

  Future<String> addTransaction({
    required String householdId,
    required String txType, // EXPENSE | INCOME | TRANSFER | SAVING_IN
    required int amount,
    String? categoryId,
    String? accountId,
    String? toAccountId,
    String? billInstanceId,
    String? receiptPath,
    bool deductFromAccountOnSaving = false,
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
          accountId: Value(accountId),
          toAccountId: Value(toAccountId),
          billInstanceId: Value(billInstanceId),
          txType: Value(txType),
          amount: amount,
          note: Value(note.trim()),
          receiptPath: Value(receiptPath),
          occurredAt: txTime,
          mutationId: Value(mutationId),
          createdBy: Value(createdBy),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      // Update Funding Account balances based on transaction type.
      switch (txType) {
        case 'EXPENSE':
          await _adjustAccountBalance(accountId, -amount, now);
        case 'INCOME':
          await _adjustAccountBalance(accountId, amount, now);
        case 'TRANSFER':
          await _adjustAccountBalance(accountId, -amount, now);
          await _adjustAccountBalance(toAccountId, amount, now);
        case 'SAVING_IN':
          if (deductFromAccountOnSaving) {
            await _adjustAccountBalance(accountId, -amount, now);
          }
      }

      // If this transaction comes from a bill payment, mark the bill PAID atomically
      // and update INSTALLMENT progress toward Nominal Lunas.
      if (billInstanceId != null && billInstanceId.isNotEmpty) {
        final bill = await (select(billInstances)
              ..where((b) => b.id.equals(billInstanceId)))
            .getSingleOrNull();

        await (update(billInstances)..where((b) => b.id.equals(billInstanceId)))
            .write(
          BillInstancesCompanion(
            status: const Value('PAID'),
            paidTransactionId: Value(id),
            updatedBy: Value(createdBy),
            updatedAt: Value(now),
          ),
        );

        if (bill != null) {
          await _enqueueOutbox(
            entityType: 'bill_instances',
            entityId: bill.id,
            operation: 'UPSERT',
            payload: {
              'id': bill.id,
              'household_id': bill.householdId,
              'template_id': bill.templateId,
              'category_id': bill.categoryId,
              'title': bill.title,
              'estimated_amount': bill.estimatedAmount,
              'period_key': bill.periodKey,
              'due_at': bill.dueAt.toIso8601String(),
              'status': 'PAID',
              'snoozed_until': null,
              'paid_transaction_id': id,
              'updated_at': now.toIso8601String(),
            },
          );

          final tpl = await (select(billTemplates)
                ..where((t) => t.id.equals(bill.templateId)))
              .getSingleOrNull();
          if (tpl != null && tpl.billKind == 'INSTALLMENT') {
            final nextPaid = tpl.paidTotalAmount + amount;
            final reachedPayoff = tpl.totalPayoffAmount != null &&
                tpl.totalPayoffAmount! > 0 &&
                nextPaid >= tpl.totalPayoffAmount!;
            await (update(billTemplates)..where((t) => t.id.equals(tpl.id)))
                .write(
              BillTemplatesCompanion(
                paidTotalAmount: Value(nextPaid),
                isActive: Value(!reachedPayoff),
                updatedAt: Value(now),
              ),
            );
            await _enqueueOutbox(
              entityType: 'bill_templates',
              entityId: tpl.id,
              operation: 'UPSERT',
              payload: {
                'id': tpl.id,
                'household_id': tpl.householdId,
                'category_id': tpl.categoryId,
                'title': tpl.title,
                'estimated_amount': tpl.estimatedAmount,
                'bill_kind': tpl.billKind,
                'total_payoff_amount': tpl.totalPayoffAmount,
                'paid_total_amount': nextPaid,
                'schedule_type': tpl.scheduleType,
                'due_day': tpl.dueDay,
                'due_weekday': tpl.dueWeekday,
                'due_date': tpl.dueDate?.toIso8601String(),
                'reminder_hour': tpl.reminderHour,
                'reminder_minute': tpl.reminderMinute,
                'is_active': !reachedPayoff,
                'updated_at': now.toIso8601String(),
              },
            );
          }
        }
      }

      // If this is quick-input INCOME, also mirror a RECEIVED income entry with the SAME UUID
      // so deleting/editing from either Transaksi or Pemasukan stays strictly synchronized.
      if (txType == 'INCOME') {
        final hh = await (db.select(db.households)
              ..where((h) => h.id.equals(householdId)))
            .getSingleOrNull();
        final periodMonth = PeriodHelper.currentPeriodMonth(
          monthStartDay: hh?.monthStartDay ?? 1,
          now: txTime.toLocal(),
        );
        final incomeTitle = note.trim().isEmpty ? 'Pemasukan Tambahan' : note.trim();
        await into(incomeEntries).insert(
          IncomeEntriesCompanion.insert(
            id: id,
            householdId: householdId,
            accountId: Value(accountId),
            title: incomeTitle,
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
        await _enqueueOutbox(
          entityType: 'income_entries',
          entityId: id,
          operation: 'UPSERT',
          payload: {
            'id': id,
            'household_id': householdId,
            'source_id': null,
            'account_id': accountId,
            'title': incomeTitle,
            'income_type': 'VARIABLE',
            'period_month': periodMonth,
            'status': 'RECEIVED',
            'amount': amount,
            'received_at': txTime.toIso8601String(),
            'updated_at': now.toIso8601String(),
          },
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
          'account_id': accountId,
          'to_account_id': toAccountId,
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

  Future<void> deleteTransaction(String txId) async {
    final existing = await (select(transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingleOrNull();
    if (existing == null || existing.deletedAt != null) return;

    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(transactions)..where((t) => t.id.equals(txId))).write(
        TransactionsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      // Reverse Funding Account effects
      switch (existing.txType) {
        case 'EXPENSE':
          await _adjustAccountBalance(existing.accountId, existing.amount, now);
        case 'INCOME':
          await _adjustAccountBalance(existing.accountId, -existing.amount, now);
        case 'TRANSFER':
          await _adjustAccountBalance(existing.accountId, existing.amount, now);
          await _adjustAccountBalance(existing.toAccountId, -existing.amount, now);
        case 'SAVING_IN':
          await _adjustAccountBalance(existing.accountId, existing.amount, now);
        case 'INVEST_IN':
          await _adjustAccountBalance(existing.accountId, existing.amount, now);
      }

      // If deleting an INCOME transaction, also remove its mirrored IncomeEntry so
      // Pemasukan page stays synchronized and never double-subtracts the account balance.
      if (existing.txType == 'INCOME') {
        final mirroredIncome = await _findMirroredIncomeEntry(existing);
        if (mirroredIncome != null) {
          await (update(incomeEntries)
                ..where((i) => i.id.equals(mirroredIncome.id)))
              .write(
            IncomeEntriesCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
          await _enqueueOutbox(
            entityType: 'income_entries',
            entityId: mirroredIncome.id,
            operation: 'DELETE',
            payload: {
              'id': mirroredIncome.id,
              'deleted_at': now.toIso8601String(),
              'updated_at': now.toIso8601String(),
            },
          );
        }
      }

      // If deleting a bill payment transaction, restore the BillInstance back to UPCOMING
      // and decrement INSTALLMENT paidTotalAmount if applicable.
      if (existing.billInstanceId != null &&
          existing.billInstanceId!.isNotEmpty) {
        final bill = await (select(billInstances)
              ..where((b) => b.id.equals(existing.billInstanceId!)))
            .getSingleOrNull();
        if (bill != null &&
            bill.deletedAt == null &&
            bill.paidTransactionId == existing.id) {
          await (update(billInstances)..where((b) => b.id.equals(bill.id)))
              .write(
            BillInstancesCompanion(
              status: const Value('UPCOMING'),
              paidTransactionId: const Value(null),
              updatedAt: Value(now),
            ),
          );
          await _enqueueOutbox(
            entityType: 'bill_instances',
            entityId: bill.id,
            operation: 'UPSERT',
            payload: {
              'id': bill.id,
              'household_id': bill.householdId,
              'template_id': bill.templateId,
              'category_id': bill.categoryId,
              'title': bill.title,
              'estimated_amount': bill.estimatedAmount,
              'period_key': bill.periodKey,
              'due_at': bill.dueAt.toIso8601String(),
              'status': 'UPCOMING',
              'snoozed_until': null,
              'paid_transaction_id': null,
              'updated_at': now.toIso8601String(),
            },
          );

          final tpl = await (select(billTemplates)
                ..where((t) => t.id.equals(bill.templateId)))
              .getSingleOrNull();
          if (tpl != null && tpl.billKind == 'INSTALLMENT') {
            final nextPaid = (tpl.paidTotalAmount - existing.amount)
                .clamp(0, tpl.paidTotalAmount);
            final stillActive = tpl.deletedAt == null &&
                (tpl.totalPayoffAmount == null ||
                    tpl.totalPayoffAmount! <= 0 ||
                    nextPaid < tpl.totalPayoffAmount!);
            await (update(billTemplates)..where((t) => t.id.equals(tpl.id)))
                .write(
              BillTemplatesCompanion(
                paidTotalAmount: Value(nextPaid),
                isActive: Value(stillActive),
                updatedAt: Value(now),
              ),
            );
            await _enqueueOutbox(
              entityType: 'bill_templates',
              entityId: tpl.id,
              operation: 'UPSERT',
              payload: {
                'id': tpl.id,
                'household_id': tpl.householdId,
                'category_id': tpl.categoryId,
                'title': tpl.title,
                'estimated_amount': tpl.estimatedAmount,
                'bill_kind': tpl.billKind,
                'total_payoff_amount': tpl.totalPayoffAmount,
                'paid_total_amount': nextPaid,
                'schedule_type': tpl.scheduleType,
                'due_day': tpl.dueDay,
                'due_weekday': tpl.dueWeekday,
                'due_date': tpl.dueDate?.toIso8601String(),
                'reminder_hour': tpl.reminderHour,
                'reminder_minute': tpl.reminderMinute,
                'is_active': stillActive,
                'updated_at': now.toIso8601String(),
              },
            );
          }
        }
      }

      await _enqueueOutbox(
        entityType: 'transactions',
        entityId: txId,
        operation: 'DELETE',
        payload: {
          'id': txId,
          'deleted_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    });

    final receiptPath = existing.receiptPath?.trim();
    if (receiptPath != null && receiptPath.isNotEmpty) {
      try {
        final stillReferenced = await (select(transactions)
              ..where(
                (t) =>
                    t.deletedAt.isNull() & t.receiptPath.equals(receiptPath),
              )
              ..limit(1))
            .getSingleOrNull();
        if (stillReferenced == null) {
          final file = File(receiptPath);
          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (_) {}
    }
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
          ..orderBy([
            (t) => OrderingTerm.asc(t.retryCount),
            (t) => OrderingTerm.asc(t.localSeq),
          ])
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

  Future<IncomeEntry?> _findMirroredIncomeEntry(Transaction tx) async {
    final byId = await (select(incomeEntries)
          ..where((i) => i.id.equals(tx.id) & i.deletedAt.isNull()))
        .getSingleOrNull();
    if (byId != null) return byId;

    final expectedTitle =
        tx.note.trim().isEmpty ? 'Pemasukan Tambahan' : tx.note.trim();
    final minTime = tx.occurredAt.subtract(const Duration(seconds: 10));
    final maxTime = tx.occurredAt.add(const Duration(seconds: 10));
    final candidates = await (select(incomeEntries)
          ..where(
            (i) =>
                i.householdId.equals(tx.householdId) &
                i.deletedAt.isNull() &
                i.status.equals('RECEIVED') &
                i.amount.equals(tx.amount) &
                i.title.equals(expectedTitle),
          ))
        .get();
    for (final c in candidates) {
      if ((c.accountId ?? '') != (tx.accountId ?? '')) continue;
      final rec = c.receivedAt;
      if (rec != null && !rec.isBefore(minTime) && !rec.isAfter(maxTime)) {
        return c;
      }
    }
    return null;
  }

  Future<Transaction?> _findMirroredIncomeTransaction(IncomeEntry entry) async {
    final byId = await (select(transactions)
          ..where(
            (t) =>
                t.id.equals(entry.id) &
                t.txType.equals('INCOME') &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (byId != null) return byId;

    final rec = entry.receivedAt;
    if (rec == null) return null;
    final minTime = rec.subtract(const Duration(seconds: 10));
    final maxTime = rec.add(const Duration(seconds: 10));
    final candidates = await (select(transactions)
          ..where(
            (t) =>
                t.householdId.equals(entry.householdId) &
                t.txType.equals('INCOME') &
                t.deletedAt.isNull() &
                t.amount.equals(entry.amount),
          ))
        .get();
    for (final c in candidates) {
      if ((c.accountId ?? '') != (entry.accountId ?? '')) continue;
      final txTitle =
          c.note.trim().isEmpty ? 'Pemasukan Tambahan' : c.note.trim();
      if (txTitle != entry.title.trim()) continue;
      if (!c.occurredAt.isBefore(minTime) && !c.occurredAt.isAfter(maxTime)) {
        return c;
      }
    }
    return null;
  }
}
