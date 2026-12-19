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
  static const String metaMemberDisplayName = 'member_display_name';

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
    String? serverMemberId,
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

      final resolvedMemberId =
          (serverMemberId != null && serverMemberId.isNotEmpty)
              ? serverMemberId
              : null;
      if (resolvedMemberId != null) {
        final existingOld = await (select(householdMembers)
              ..where((m) => m.householdId.equals(oldHouseholdId))
              ..limit(1))
            .getSingleOrNull();
        final joinedAt = existingOld?.joinedAt ?? now;
        await (delete(householdMembers)
              ..where(
                (m) =>
                    m.householdId.equals(oldHouseholdId) |
                    (m.householdId.equals(newHouseholdId) &
                        m.userId.equals(cloudUserId)),
              ))
            .go();
        await into(householdMembers).insertOnConflictUpdate(
          HouseholdMembersCompanion.insert(
            id: resolvedMemberId,
            householdId: newHouseholdId,
            userId: cloudUserId,
            displayName: displayName.trim(),
            role: const Value('OWNER'),
            joinedAt: Value(joinedAt),
            updatedAt: Value(now),
          ),
        );
      } else {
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
      }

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
      // Drop stale pre-migration `households` and `household_members` outbox rows
      // because the server RPC already created both atomically with the cloud UUIDs.
      await (delete(syncOutbox)
            ..where(
              (s) =>
                  (s.entityType.equals('households') &
                      s.entityId.equals(oldHouseholdId)) |
                  s.entityType.equals('household_members'),
            ))
          .go();
      await setMeta(metaActiveHouseholdId, newHouseholdId);
      await setMeta(metaLocalUserId, cloudUserId);
      await setMeta(metaMemberDisplayName, displayName.trim());

      // Enqueue parent tables first, then child tables so foreign keys resolve cleanly.
      final accounts = await (select(fundingAccounts)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final a in accounts) {
        await _enqueue('funding_accounts', a.id, {
          'id': a.id,
          'household_id': newHouseholdId,
          'name': a.name,
          'account_type': a.accountType,
          'purpose': a.purpose,
          'balance': a.balance,
          'opening_balance': a.openingBalance,
          'balance_as_of': a.balanceAsOf?.toIso8601String(),
          'icon_key': a.iconKey,
          'sort_order': a.sortOrder,
          'is_active': a.isActive,
          'deleted_at': a.deletedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }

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
          'target_amount': c.targetAmount,
          'category_kind': c.categoryKind,
          'icon_key': c.iconKey,
          'sort_order': c.sortOrder,
          'is_active': c.isActive,
          'deleted_at': c.deletedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }

      final tpls = await (select(billTemplates)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final b in tpls) {
        await _enqueue('bill_templates', b.id, {
          'id': b.id,
          'household_id': newHouseholdId,
          'category_id': b.categoryId,
          'title': b.title,
          'estimated_amount': b.estimatedAmount,
          'bill_kind': b.billKind,
          'total_payoff_amount': b.totalPayoffAmount,
          'paid_total_amount': b.paidTotalAmount,
          'schedule_type': b.scheduleType,
          'due_day': b.dueDay,
          'due_weekday': b.dueWeekday,
          'due_date': b.dueDate?.toIso8601String(),
          'reminder_hour': b.reminderHour,
          'reminder_minute': b.reminderMinute,
          'is_active': b.isActive,
          'deleted_at': b.deletedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }

      final bills = await (select(billInstances)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final bi in bills) {
        await _enqueue('bill_instances', bi.id, {
          'id': bi.id,
          'household_id': newHouseholdId,
          'template_id': bi.templateId,
          'category_id': bi.categoryId,
          'title': bi.title,
          'estimated_amount': bi.estimatedAmount,
          'period_key': bi.periodKey,
          'due_at': bi.dueAt.toIso8601String(),
          'status': bi.status,
          'snoozed_until': bi.snoozedUntil?.toIso8601String(),
          'paid_transaction_id': bi.paidTransactionId,
          'deleted_at': bi.deletedAt?.toIso8601String(),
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
          'account_id': e.accountId,
          'title': e.title,
          'income_type': e.incomeType,
          'period_month': e.periodMonth,
          'status': e.status,
          'amount': e.amount,
          'received_at': e.receivedAt?.toIso8601String(),
          'deleted_at': e.deletedAt?.toIso8601String(),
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
          'account_id': tx.accountId,
          'to_account_id': tx.toAccountId,
          'bill_instance_id': tx.billInstanceId,
          'tx_type': tx.txType,
          'amount': tx.amount,
          'note': tx.note,
          'occurred_at': tx.occurredAt.toIso8601String(),
          'mutation_id': tx.mutationId ?? _uuid.v4(),
          'deleted_at': tx.deletedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }

      final assets = await (select(assetHoldings)
            ..where((t) => t.householdId.equals(newHouseholdId)))
          .get();
      for (final asset in assets) {
        await _enqueue('asset_holdings', asset.id, {
          'id': asset.id,
          'household_id': newHouseholdId,
          'name': asset.name,
          'asset_type': asset.assetType,
          'quantity_label': asset.quantityLabel,
          'cost_basis': asset.costBasis,
          'current_value': asset.currentValue,
          'notes': asset.notes,
          'is_active': asset.isActive,
          'deleted_at': asset.deletedAt?.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }
    });
  }

  Future<void> clearSavedMemberDisplayName() async {
    await (delete(localMeta)..where((t) => t.key.equals(metaMemberDisplayName)))
        .go();
  }

  Future<bool> hasMemberForUser(String householdId, String userId) async {
    final row = await (select(householdMembers)
          ..where(
            (m) => m.householdId.equals(householdId) & m.userId.equals(userId),
          )
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  Future<void> switchActiveHousehold({
    required String householdId,
    required String userId,
    String? displayName,
  }) async {
    await setMeta(metaActiveHouseholdId, householdId);
    await setMeta(metaLocalUserId, userId);
    await setMeta(metaDefaultAccountsSeeded, 'true');
    if (displayName != null && displayName.trim().isNotEmpty) {
      await setMeta(metaMemberDisplayName, displayName.trim());
    }
  }

  /// Switches to an existing cloud household after login/reinstall and cleans up
  /// an unused fresh local guest household so stale seed rows don't pollute outbox.
  Future<void> switchToCloudHouseholdAndCleanGuest({
    required String? oldGuestHouseholdId,
    required String cloudHouseholdId,
    required String cloudUserId,
    String? displayName,
  }) async {
    await transaction(() async {
      await switchActiveHousehold(
        householdId: cloudHouseholdId,
        userId: cloudUserId,
        displayName: displayName,
      );

      if (oldGuestHouseholdId != null &&
          oldGuestHouseholdId.isNotEmpty &&
          oldGuestHouseholdId != cloudHouseholdId) {
        final hasTx = await (select(transactions)
              ..where((t) => t.householdId.equals(oldGuestHouseholdId))
              ..limit(1))
            .getSingleOrNull();
        final hasIncome = await (select(incomeEntries)
              ..where((t) => t.householdId.equals(oldGuestHouseholdId))
              ..limit(1))
            .getSingleOrNull();
        final hasAssets = await (select(assetHoldings)
              ..where((t) => t.householdId.equals(oldGuestHouseholdId))
              ..limit(1))
            .getSingleOrNull();
        final hasBills = await (select(billTemplates)
              ..where((t) => t.householdId.equals(oldGuestHouseholdId))
              ..limit(1))
            .getSingleOrNull();

        if (hasTx == null &&
            hasIncome == null &&
            hasAssets == null &&
            hasBills == null) {
          await (delete(fundingAccounts)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(budgetCategories)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(incomeSources)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(billInstances)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(billTemplates)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(achievements)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(householdMembers)
                ..where((t) => t.householdId.equals(oldGuestHouseholdId)))
              .go();
          await (delete(households)
                ..where((t) => t.id.equals(oldGuestHouseholdId)))
              .go();
          await delete(syncOutbox).go();
        } else {
          // Drop any pending outbox items tied to the abandoned guest household
          // so they never fail RLS when syncing the cloud household.
          await (delete(syncOutbox)
                ..where(
                  (s) =>
                      s.payloadJson.contains(oldGuestHouseholdId) |
                      s.entityId.equals(oldGuestHouseholdId),
                ))
              .go();
        }
      }
    });
  }

  Future<void> updateMemberDisplayName({
    required String householdId,
    required String userId,
    required String displayName,
  }) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now().toUtc();

    await transaction(() async {
      await setMeta(metaMemberDisplayName, trimmed);

      // Strictly update ONLY the member row belonging to `userId` so one
      // spouse can never overwrite the other spouse's identity.
      final member = await (select(householdMembers)
            ..where(
              (m) =>
                  m.householdId.equals(householdId) & m.userId.equals(userId),
            ))
          .getSingleOrNull();

      if (member != null) {
        await (update(householdMembers)
              ..where((m) => m.id.equals(member.id)))
            .write(
          HouseholdMembersCompanion(
            displayName: Value(trimmed),
            updatedAt: Value(now),
          ),
        );

        await _enqueue('household_members', member.id, {
          'id': member.id,
          'household_id': householdId,
          'user_id': member.userId,
          'display_name': trimmed,
          'role': member.role,
          'updated_at': now.toIso8601String(),
        });
      }
    });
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
