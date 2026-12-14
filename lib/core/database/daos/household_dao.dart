import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../app_database.dart';

part 'household_dao.g.dart';

@DriftAccessor(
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
    LocalMeta,
    SyncOutbox,
  ],
)
class HouseholdDao extends DatabaseAccessor<AppDatabase> with _$HouseholdDaoMixin {
  HouseholdDao(super.db);

  static const _uuid = Uuid();
  static const String metaActiveHouseholdId = 'active_household_id';
  static const String metaLocalUserId = 'local_user_id';
  static const String metaLastActivityDate = 'last_activity_date';
  static const String metaLastNihilDate = 'last_nihil_date';
  static const String metaNihilDates = 'nihil_dates';
  static const String metaNotifCelebrationEnabled = 'notif_celebration_enabled';
  static const String metaNotifSadEnabled = 'notif_sad_enabled';
  static const String metaLastSadNotifAt = 'last_sad_notif_at';
  static const String metaQuietStartMinutes = 'quiet_start_minutes';
  static const String metaQuietEndMinutes = 'quiet_end_minutes';
  static const String metaDefaultAccountsSeeded = 'default_funding_accounts_seeded';

  Future<String?> getMeta(String key) async {
    final row = await (select(localMeta)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Stream<String?> watchMeta(String key) {
    return (select(localMeta)..where((t) => t.key.equals(key)))
        .watchSingleOrNull()
        .map((row) => row?.value);
  }

  Future<void> setMeta(String key, String value) async {
    await into(localMeta).insertOnConflictUpdate(
      LocalMetaCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  /// Ensures a zero-friction offline workspace exists on first launch.
  Future<String> ensureLocalHouseholdInitialized() async {
    final existingId = await getMeta(metaActiveHouseholdId);
    if (existingId != null && existingId.isNotEmpty) {
      final household = await (select(households)
            ..where((h) => h.id.equals(existingId)))
          .getSingleOrNull();
      if (household != null) {
        await _ensureDefaultFundingAccountsIfNeeded(existingId);
        return existingId;
      }
    }

    final householdId = _uuid.v4();
    final localUserId = (await getMeta(metaLocalUserId)) ?? _uuid.v4();
    final inviteCode = householdId.replaceAll('-', '').substring(0, 6).toUpperCase();
    final now = DateTime.now().toUtc();

    await transaction(() async {
      await setMeta(metaLocalUserId, localUserId);
      await setMeta(metaActiveHouseholdId, householdId);

      await into(households).insert(
        HouseholdsCompanion.insert(
          id: householdId,
          name: 'Keluarga Saya',
          inviteCode: inviteCode,
          monthStartDay: const Value(1),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await into(householdMembers).insert(
        HouseholdMembersCompanion.insert(
          id: _uuid.v4(),
          householdId: householdId,
          userId: localUserId,
          displayName: 'Pengelola Utama',
          role: const Value('OWNER'),
          joinedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _seedDefaultCategories(householdId, now);
      await _seedDefaultFundingAccounts(householdId, now);
      await setMeta(metaDefaultAccountsSeeded, 'true');
    });

    return householdId;
  }

  Future<void> _ensureDefaultFundingAccountsIfNeeded(String householdId) async {
    final seeded = await getMeta(metaDefaultAccountsSeeded);
    if (seeded == 'true') return;

    final existing = await (select(fundingAccounts)
          ..where((t) => t.householdId.equals(householdId) & t.deletedAt.isNull()))
        .get();
    final now = DateTime.now().toUtc();
    await transaction(() async {
      if (existing.isEmpty) {
        await _seedDefaultFundingAccounts(householdId, now);
      }
      // Also upgrade default seeded saving-style categories if present
      await (update(budgetCategories)
            ..where(
              (c) =>
                  c.householdId.equals(householdId) &
                  (c.iconKey.equals('savings') | c.iconKey.equals('school')),
            ))
          .write(const BudgetCategoriesCompanion(categoryKind: Value('SAVING_FUND')));

      await setMeta(metaDefaultAccountsSeeded, 'true');
    });
  }

  Stream<Household?> watchActiveHousehold(String householdId) {
    return (select(households)..where((t) => t.id.equals(householdId)))
        .watchSingleOrNull();
  }

  Stream<List<HouseholdMember>> watchHouseholdMembers(String householdId) {
    return (select(householdMembers)
          ..where((t) => t.householdId.equals(householdId))
          ..orderBy([(t) => OrderingTerm.asc(t.joinedAt)]))
        .watch();
  }

  /// Rebinds all guest local records to a newly created cloud household and queues them for upload.
  Future<void> migrateLocalGuestToCloudHousehold({
    required String oldHouseholdId,
    required String newHouseholdId,
    required String newInviteCode,
    required String cloudUserId,
    required String displayName,
  }) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      final oldHh = await (select(households)
            ..where((h) => h.id.equals(oldHouseholdId)))
          .getSingleOrNull();

      await into(households).insertOnConflictUpdate(
        HouseholdsCompanion.insert(
          id: newHouseholdId,
          name: oldHh?.name ?? 'Keluarga Saya',
          inviteCode: newInviteCode,
          monthStartDay: Value(oldHh?.monthStartDay ?? 1),
          createdAt: Value(oldHh?.createdAt ?? now),
          updatedAt: Value(now),
        ),
      );

      await (update(householdMembers)
            ..where((m) => m.householdId.equals(oldHouseholdId)))
          .write(
        HouseholdMembersCompanion(
          householdId: Value(newHouseholdId),
          userId: Value(cloudUserId),
          displayName: Value(displayName.trim()),
          updatedAt: Value(now),
        ),
      );

      await (update(fundingAccounts)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(FundingAccountsCompanion(householdId: Value(newHouseholdId)));
      await (update(assetHoldings)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(AssetHoldingsCompanion(householdId: Value(newHouseholdId)));
      await (update(budgetCategories)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(BudgetCategoriesCompanion(householdId: Value(newHouseholdId)));
      await (update(incomeSources)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(IncomeSourcesCompanion(householdId: Value(newHouseholdId)));
      await (update(incomeEntries)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(IncomeEntriesCompanion(householdId: Value(newHouseholdId)));
      await (update(billTemplates)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(BillTemplatesCompanion(householdId: Value(newHouseholdId)));
      await (update(billInstances)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(BillInstancesCompanion(householdId: Value(newHouseholdId)));
      await (update(transactions)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(TransactionsCompanion(householdId: Value(newHouseholdId)));
      await (update(achievements)
            ..where((t) => t.householdId.equals(oldHouseholdId)))
          .write(AchievementsCompanion(householdId: Value(newHouseholdId)));

      await (delete(households)..where((h) => h.id.equals(oldHouseholdId))).go();
      await setMeta(metaActiveHouseholdId, newHouseholdId);
      await setMeta(metaLocalUserId, cloudUserId);

      // Enqueue migrated categories, incomes, bills, and transactions so cloud catches up.
      final cats = await (select(budgetCategories)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final c in cats) {
        await _enqueue('budget_categories', c.id, {
          'id': c.id,
          'household_id': newHouseholdId,
          'name': c.name,
          'priority': c.priority,
          'monthly_limit': c.monthlyLimit,
          'icon_key': c.iconKey,
          'sort_order': c.sortOrder,
          'is_active': c.isActive,
          'updated_at': now.toIso8601String(),
        });
      }

      final inc = await (select(incomeEntries)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final e in inc) {
        await _enqueue('income_entries', e.id, {
          'id': e.id,
          'household_id': newHouseholdId,
          'source_id': e.sourceId,
          'title': e.title,
          'income_type': e.incomeType,
          'period_month': e.periodMonth,
          'status': e.status,
          'amount': e.amount,
          'received_at': e.receivedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }

      final txs = await (select(transactions)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final tx in txs) {
        await _enqueue('transactions', tx.id, {
          'id': tx.id,
          'household_id': newHouseholdId,
          'category_id': tx.categoryId,
          'bill_instance_id': tx.billInstanceId,
          'tx_type': tx.txType,
          'amount': tx.amount,
          'note': tx.note,
          'occurred_at': tx.occurredAt.toIso8601String(),
          'mutation_id': tx.mutationId ?? _uuid.v4(),
          'updated_at': now.toIso8601String(),
        });
      }
    });
  }

  Future<void> switchActiveHousehold({
    required String householdId,
    required String userId,
  }) async {
    await setMeta(metaActiveHouseholdId, householdId);
    await setMeta(metaLocalUserId, userId);
  }

  Future<void> _enqueue(
    String entityType,
    String entityId,
    Map<String, Object?> payload,
  ) async {
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        mutationId: _uuid.v4(),
        entityType: entityType,
        entityId: entityId,
        operation: 'UPSERT',
        payloadJson: jsonEncode(payload),
      ),
    );
  }

  Future<void> updateHouseholdSettings({
    required String householdId,
    required String name,
    required int monthStartDay,
  }) async {
    final now = DateTime.now().toUtc();
    final clampedDay = monthStartDay.clamp(1, 28);
    await transaction(() async {
      await (update(households)..where((h) => h.id.equals(householdId))).write(
        HouseholdsCompanion(
          name: Value(name.trim()),
          monthStartDay: Value(clampedDay),
          updatedAt: Value(now),
        ),
      );

      await into(syncOutbox).insert(
        SyncOutboxCompanion.insert(
          mutationId: _uuid.v4(),
          entityType: 'households',
          entityId: householdId,
          operation: 'UPSERT',
          payloadJson: jsonEncode({
            'id': householdId,
            'name': name.trim(),
            'month_start_day': clampedDay,
            'updated_at': now.toIso8601String(),
          }),
        ),
      );
    });
  }

  Future<void> _seedDefaultCategories(String householdId, DateTime now) async {
    final defaults =
        <(String name, int priority, int limit, String kind, String icon, int order)>[
      ('Belanja Dapur & Pokok', 1, 2000000, 'EXPENSE', 'shopping_basket', 1),
      ('Listrik, Air & Internet', 1, 750000, 'EXPENSE', 'bolt', 2),
      ('Cicilan / Tempat Tinggal', 1, 1500000, 'EXPENSE', 'home', 3),
      ('Transportasi Harian', 1, 500000, 'EXPENSE', 'directions_car', 4),
      ('Dana Darurat & Tabungan', 2, 1000000, 'SAVING_FUND', 'savings', 5),
      ('Kesehatan & Obat', 2, 350000, 'EXPENSE', 'medical_services', 6),
      ('Pendidikan / Anak', 2, 500000, 'SAVING_FUND', 'school', 7),
      ('Jajan, Kopi & Hiburan', 3, 400000, 'EXPENSE', 'local_cafe', 8),
      ('Wishlist & Lainnya', 3, 250000, 'EXPENSE', 'card_giftcard', 9),
    ];

    for (final item in defaults) {
      final id = _uuid.v4();
      await into(budgetCategories).insert(
        BudgetCategoriesCompanion.insert(
          id: id,
          householdId: householdId,
          name: item.$1,
          priority: item.$2,
          monthlyLimit: Value(item.$3),
          categoryKind: Value(item.$4),
          iconKey: Value(item.$5),
          sortOrder: Value(item.$6),
          isActive: const Value(true),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }
  }

  Future<void> _seedDefaultFundingAccounts(
    String householdId,
    DateTime now,
  ) async {
    final accounts =
        <(String name, String type, String purpose, String icon, int order)>[
      ('Dompet Tunai', 'CASH', 'Belanja harian & keperluan mendadak', 'payments', 1),
      ('Rekening Bank', 'BANK', 'Gaji, tagihan rutin & tabungan', 'account_balance', 2),
      ('E-Wallet', 'EWALLET', 'Transportasi, jajan & belanja online', 'smartphone', 3),
    ];

    for (final acc in accounts) {
      await into(fundingAccounts).insert(
        FundingAccountsCompanion.insert(
          id: _uuid.v4(),
          householdId: householdId,
          name: acc.$1,
          accountType: Value(acc.$2),
          purpose: Value(acc.$3),
          balance: const Value(0),
          iconKey: Value(acc.$4),
          sortOrder: Value(acc.$5),
          isActive: const Value(true),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }
  }
}
