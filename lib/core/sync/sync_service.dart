import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_env.dart';
import '../database/app_database.dart';
import '../database/daos/household_dao.dart';
import 'sync_conflict_resolver.dart';

enum SyncEnginePhase { idle, syncing, offline }

class SyncService {
  SyncService({
    required this.db,
    SupabaseClient? supabase,
    Connectivity? connectivity,
  })  : _supabase = supabase,
        _connectivity = connectivity ?? Connectivity();

  final AppDatabase db;
  final SupabaseClient? _supabase;
  final Connectivity _connectivity;

  final _phaseController = StreamController<SyncEnginePhase>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _realtimeChannel;
  String? _subscribedHouseholdId;
  String? _startedHouseholdId;
  String? _activeHouseholdId;
  Future<void>? _inFlightSyncNow;
  bool _isFlushing = false;
  bool _isPulling = false;
  bool _isOnline = true;
  bool _authSyncPaused = false;
  String? _lastErrorMessage;

  void setAuthSyncPaused(bool paused) {
    _authSyncPaused = paused;
  }

  Stream<SyncEnginePhase> get phaseStream => _phaseController.stream;
  bool get isOnline => _isOnline;
  String? get lastErrorMessage => _lastErrorMessage;

  Future<void> start(String householdId) async {
    final alreadyStartedSame =
        _startedHouseholdId == householdId && _connectivitySub != null;
    _activeHouseholdId = householdId;
    _startedHouseholdId = householdId;

    if (alreadyStartedSame) {
      if (AppEnv.isCloudSyncConfigured &&
          _supabase != null &&
          _supabase.auth.currentUser != null) {
        _subscribeRealtime(householdId);
      }
      return;
    }

    final initialResults = await _connectivity.checkConnectivity();
    _isOnline = _hasNetwork(initialResults);
    _emitPhase(_isOnline ? SyncEnginePhase.idle : SyncEnginePhase.offline);

    _connectivitySub?.cancel();
    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      final nowOnline = _hasNetwork(results);
      _isOnline = nowOnline;
      if (nowOnline) {
        _emitPhase(SyncEnginePhase.idle);
        unawaited(syncNow());
      } else {
        _emitPhase(SyncEnginePhase.offline);
      }
    });

    if (AppEnv.isCloudSyncConfigured && _supabase != null) {
      _authSub?.cancel();
      _authSub = _supabase.auth.onAuthStateChange.listen((data) {
        if (_authSyncPaused) return;
        if (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.tokenRefreshed) {
          final targetId = _activeHouseholdId;
          if (targetId != null) {
            _subscribeRealtime(targetId);
            if (_isOnline) {
              unawaited(syncNow(householdId: targetId));
            }
          }
        } else if (data.event == AuthChangeEvent.signedOut) {
          unawaited(stopRealtime());
        }
      });

      if (_supabase.auth.currentUser != null) {
        _subscribeRealtime(householdId);
        if (_isOnline) {
          unawaited(syncNow(householdId: householdId));
        }
      }
    }
  }

  Future<void> _disposeChannel(
    SupabaseClient client,
    RealtimeChannel channel,
  ) async {
    try {
      await channel.unsubscribe();
      await client.removeChannel(channel);
    } catch (_) {}
  }

  Future<void> stopRealtime() async {
    final old = _realtimeChannel;
    _realtimeChannel = null;
    _subscribedHouseholdId = null;
    _startedHouseholdId = null;
    if (old != null) {
      try {
        await old.unsubscribe();
        await _supabase?.removeChannel(old);
      } catch (_) {}
    }
  }

  /// Performs a full two-way sync: pushes local outbox first, then pulls remote snapshot.
  Future<void> syncNow({String? householdId}) {
    final existing = _inFlightSyncNow;
    if (existing != null) return existing;

    final future = _runSyncNow(householdId: householdId).whenComplete(() {
      _inFlightSyncNow = null;
    });
    _inFlightSyncNow = future;
    return future;
  }

  Future<void> _runSyncNow({String? householdId}) async {
    final client = _supabase;
    if (!AppEnv.isCloudSyncConfigured || client == null) return;
    if (!_isOnline || client.auth.currentUser == null) return;

    final targetId = householdId ??
        _activeHouseholdId ??
        await db.householdDao.getMeta(HouseholdDao.metaActiveHouseholdId);
    if (targetId == null || targetId.isEmpty) return;
    _activeHouseholdId = targetId;

    await flushOutbox();
    if (_isPulling) return;
    _isPulling = true;
    _emitPhase(SyncEnginePhase.syncing);
    try {
      await pullFullHouseholdSnapshot(targetId);
    } catch (e) {
      _lastErrorMessage = e.toString();
    } finally {
      _isPulling = false;
      _emitPhase(_isOnline ? SyncEnginePhase.idle : SyncEnginePhase.offline);
    }
  }

  bool _hasNetwork(List<ConnectivityResult> results) {
    return results.any((r) => r != ConnectivityResult.none);
  }

  /// Pulls existing cloud household records into local SQLite (used after joining via invite code).
  Future<void> pullFullHouseholdSnapshot(String householdId) async {
    final client = _supabase;
    if (!AppEnv.isCloudSyncConfigured || client == null) return;
    if (client.auth.currentUser == null) return;

    final hh = await client
        .from('households')
        .select()
        .eq('id', householdId)
        .maybeSingle();
    if (hh != null) {
      await _mergeRemoteHousehold(hh, forceOverwrite: true);
    }

    final members = await client
        .from('household_members')
        .select()
        .eq('household_id', householdId);
    for (final m in members) {
      await _upsertLocalMemberDeduplicated(m, forceOverwrite: true);
    }

    final accounts = await client
        .from('funding_accounts')
        .select()
        .eq('household_id', householdId);
    for (final r in accounts) {
      await _mergeRemoteFundingAccount(r);
    }

    final assets = await client
        .from('asset_holdings')
        .select()
        .eq('household_id', householdId);
    for (final r in assets) {
      await _mergeRemoteAssetHolding(r);
    }

    final cats = await client
        .from('budget_categories')
        .select()
        .eq('household_id', householdId);
    for (final r in cats) {
      await _mergeRemoteCategory(r);
    }

    final sources = await client
        .from('income_sources')
        .select()
        .eq('household_id', householdId);
    for (final r in sources) {
      await _mergeRemoteIncomeSource(r);
    }

    final incomes = await client
        .from('income_entries')
        .select()
        .eq('household_id', householdId);
    for (final r in incomes) {
      await _mergeRemoteIncomeEntry(r);
    }

    final templates = await client
        .from('bill_templates')
        .select()
        .eq('household_id', householdId);
    for (final r in templates) {
      await _mergeRemoteBillTemplate(r);
    }

    final bills = await client
        .from('bill_instances')
        .select()
        .eq('household_id', householdId);
    for (final r in bills) {
      await _mergeRemoteBillInstance(r);
    }

    final txs = await client
        .from('transactions')
        .select()
        .eq('household_id', householdId);
    for (final r in txs) {
      await _mergeRemoteTransaction(r);
    }

    await db.financeDao.recalculateHouseholdBalances(householdId);
  }

  /// Flushes local outbox mutations with idempotency, prioritizing fresh items
  /// so a single failing row never permanently blocks newer mutations.
  Future<void> flushOutbox() async {
    if (_isFlushing || !_isOnline) return;
    if (!AppEnv.isCloudSyncConfigured || _supabase == null) return;
    if (_supabase.auth.currentUser == null) return;

    _isFlushing = true;
    _lastErrorMessage = null;
    _emitPhase(SyncEnginePhase.syncing);

    try {
      final attemptedSeqs = <int>{};
      while (true) {
        final batch = await db.financeDao.getPendingOutboxBatch(limit: 25);
        final nextItems =
            batch.where((item) => !attemptedSeqs.contains(item.localSeq)).toList();
        if (nextItems.isEmpty) break;

        for (final item in nextItems) {
          attemptedSeqs.add(item.localSeq);
          try {
            await _pushMutation(item);
            await db.financeDao.markOutboxItemSynced(item.localSeq);
          } catch (e) {
            _lastErrorMessage = e.toString();
            await db.financeDao.incrementOutboxRetry(item.localSeq);
          }
        }
      }
    } finally {
      _isFlushing = false;
      _emitPhase(_isOnline ? SyncEnginePhase.idle : SyncEnginePhase.offline);
    }
  }

  Future<void> _pushMutation(SyncOutboxData item) async {
    final client = _supabase;
    if (client == null) return;

    final payload = jsonDecode(item.payloadJson) as Map<String, dynamic>;
    final table = item.entityType;
    final activeHouseholdId =
        await db.householdDao.getMeta(HouseholdDao.metaActiveHouseholdId);

    if (table == 'households') {
      // Only update the currently active cloud household; discard stale guest household rows.
      if (activeHouseholdId != null && item.entityId != activeHouseholdId) {
        return;
      }
      final updatePayload = Map<String, dynamic>.from(payload)..remove('id');
      await client
          .from('households')
          .update(updatePayload)
          .eq('id', item.entityId);
      return;
    }

    // Discard any queued child records belonging to a different/abandoned
    // household so they never pollute or fail RLS on the active cloud household.
    final payloadHhId = payload['household_id'] as String?;
    if (activeHouseholdId != null &&
        payloadHhId != null &&
        payloadHhId != activeHouseholdId) {
      return;
    }

    if (table == 'household_members') {
      final currentUserId = client.auth.currentUser?.id;
      final payloadUserId = payload['user_id'] as String?;
      final targetHouseholdId =
          activeHouseholdId ?? (payload['household_id'] as String?);
      // Discard pre-cloud guest member rows that lack a valid auth UUID.
      if (payloadUserId == null ||
          payloadUserId == 'local-user-default' ||
          targetHouseholdId == null) {
        return;
      }

      // Update by natural key (household_id, user_id) first so mismatched local
      // member UUIDs never trigger 23505 on household_members_household_id_user_id_key.
      final updatedRows = await client
          .from('household_members')
          .update({
            'display_name': payload['display_name'],
            'updated_at': payload['updated_at'],
          })
          .eq('household_id', targetHouseholdId)
          .eq('user_id', payloadUserId)
          .select();

      if (updatedRows.isNotEmpty) {
        await _upsertLocalMemberDeduplicated(
          updatedRows.first,
          forceOverwrite: true,
        );
        return;
      }

      // Never attempt to INSERT a member row for another/guest user_id; RLS blocks it.
      if (currentUserId != null && payloadUserId != currentUserId) {
        return;
      }

      final upsertPayload = Map<String, dynamic>.from(payload)
        ..['household_id'] = targetHouseholdId;
      await client
          .from('household_members')
          .upsert(upsertPayload, onConflict: 'household_id,user_id');
      return;
    }

    // Soft deletes only carry partial fields (`deleted_at`, `is_active`, `updated_at`)
    // so push via `.update()` instead of `.upsert()` to satisfy NOT NULL & RLS policies.
    if (item.operation == 'DELETE' ||
        (payload.containsKey('deleted_at') &&
            !payload.containsKey('household_id'))) {
      final updatePayload = Map<String, dynamic>.from(payload)
        ..remove('id')
        ..remove('household_id');
      await client.from(table).update(updatePayload).eq('id', item.entityId);
      return;
    }

    // Idempotent upsert (even soft deletes set `deleted_at` via upsert).
    await client.from(table).upsert(payload);
  }

  void _subscribeRealtime(String householdId) {
    final client = _supabase;
    if (client == null) return;
    if (_subscribedHouseholdId == householdId && _realtimeChannel != null) {
      return;
    }

    final old = _realtimeChannel;
    _realtimeChannel = null;
    _subscribedHouseholdId = householdId;
    if (old != null) {
      unawaited(_disposeChannel(client, old));
    }
    final hhFilter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'household_id',
      value: householdId,
    );
    var channel = client.channel('household:$householdId').onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'households',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: householdId,
          ),
          callback: (payload) {
            unawaited(_applyRemoteChange(payload));
          },
        );

    const syncedTables = [
      'household_members',
      'funding_accounts',
      'asset_holdings',
      'income_sources',
      'income_entries',
      'budget_categories',
      'bill_templates',
      'bill_instances',
      'transactions',
    ];
    for (final tbl in syncedTables) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: tbl,
        filter: hhFilter,
        callback: (payload) {
          unawaited(_applyRemoteChange(payload));
        },
      );
    }

    _realtimeChannel = channel.subscribe();
  }

  Future<void> _applyRemoteChange(PostgresChangePayload payload) async {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    try {
      switch (payload.table) {
        case 'households':
          await _mergeRemoteHousehold(record);
        case 'household_members':
          await _mergeRemoteMember(record);
        case 'funding_accounts':
          await _mergeRemoteFundingAccount(record);
          if (record['household_id'] case final String hhId) {
            await db.financeDao.recalculateHouseholdBalances(hhId);
          }
        case 'asset_holdings':
          await _mergeRemoteAssetHolding(record);
        case 'income_sources':
          await _mergeRemoteIncomeSource(record);
        case 'budget_categories':
          await _mergeRemoteCategory(record);
        case 'income_entries':
          await _mergeRemoteIncomeEntry(record);
          if (record['household_id'] case final String hhId) {
            await db.financeDao.recalculateHouseholdBalances(hhId);
          }
        case 'bill_templates':
          await _mergeRemoteBillTemplate(record);
        case 'bill_instances':
          await _mergeRemoteBillInstance(record);
        case 'transactions':
          await _mergeRemoteTransaction(record);
          if (record['household_id'] case final String hhId) {
            await db.financeDao.recalculateHouseholdBalances(hhId);
          }
      }
    } catch (e) {
      _lastErrorMessage = e.toString();
    }
  }

  Future<void> _mergeRemoteHousehold(
    Map<String, dynamic> r, {
    bool forceOverwrite = false,
  }) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.households)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (!forceOverwrite &&
        existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.households).insertOnConflictUpdate(
          HouseholdsCompanion.insert(
            id: id,
            name: r['name'] as String,
            inviteCode: r['invite_code'] as String,
            monthStartDay: Value((r['month_start_day'] as num?)?.toInt() ?? 1),
            updatedAt: Value(remoteUpdated),
          ),
        );
  }

  Future<void> _mergeRemoteMember(Map<String, dynamic> r) async {
    await _upsertLocalMemberDeduplicated(r);
  }

  Future<void> _upsertLocalMemberDeduplicated(
    Map<String, dynamic> r, {
    bool forceOverwrite = false,
  }) async {
    final id = r['id'] as String?;
    final householdId = r['household_id'] as String?;
    final userId = r['user_id'] as String?;
    if (id == null || householdId == null || userId == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existingById = await (db.select(db.householdMembers)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    final existingByKey = existingById ??
        await (db.select(db.householdMembers)
              ..where(
                (t) =>
                    t.householdId.equals(householdId) &
                    t.userId.equals(userId),
              )
              ..limit(1))
            .getSingleOrNull();

    if (!forceOverwrite &&
        existingByKey != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existingByKey.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.transaction(() async {
      await (db.delete(db.householdMembers)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.userId.equals(userId) &
                  t.id.isNotValue(id),
            ))
          .go();
      await db.into(db.householdMembers).insertOnConflictUpdate(
            HouseholdMembersCompanion.insert(
              id: id,
              householdId: householdId,
              userId: userId,
              displayName: r['display_name'] as String,
              role: Value((r['role'] as String?) ?? 'PARTNER'),
              joinedAt: Value(
                r['joined_at'] != null
                    ? DateTime.parse(r['joined_at'] as String).toUtc()
                    : remoteUpdated,
              ),
              updatedAt: Value(remoteUpdated),
            ),
          );
    });
  }

  Future<void> _mergeRemoteFundingAccount(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.fundingAccounts)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.fundingAccounts).insertOnConflictUpdate(
          FundingAccountsCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            name: r['name'] as String,
            accountType: Value((r['account_type'] as String?) ?? 'CASH'),
            purpose: Value((r['purpose'] as String?) ?? ''),
            balance: Value((r['balance'] as num?)?.toInt() ?? 0),
            openingBalance: Value(
              (r['opening_balance'] as num?)?.toInt() ??
                  (r['balance'] as num?)?.toInt() ??
                  0,
            ),
            balanceAsOf: Value(
              r['balance_as_of'] != null
                  ? DateTime.parse(r['balance_as_of'] as String).toUtc()
                  : null,
            ),
            iconKey: Value((r['icon_key'] as String?) ?? 'wallet'),
            sortOrder: Value((r['sort_order'] as num?)?.toInt() ?? 0),
            isActive: Value((r['is_active'] as bool?) ?? true),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteAssetHolding(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.assetHoldings)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.assetHoldings).insertOnConflictUpdate(
          AssetHoldingsCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            name: r['name'] as String,
            assetType: Value((r['asset_type'] as String?) ?? 'GOLD'),
            quantityLabel: Value((r['quantity_label'] as String?) ?? ''),
            costBasis: Value((r['cost_basis'] as num?)?.toInt() ?? 0),
            currentValue: Value((r['current_value'] as num?)?.toInt() ?? 0),
            notes: Value((r['notes'] as String?) ?? ''),
            isActive: Value((r['is_active'] as bool?) ?? true),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteTransaction(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.transactions).insertOnConflictUpdate(
          TransactionsCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            categoryId: Value(r['category_id'] as String?),
            accountId: Value(r['account_id'] as String?),
            toAccountId: Value(r['to_account_id'] as String?),
            billInstanceId: Value(r['bill_instance_id'] as String?),
            txType: Value((r['tx_type'] as String?) ?? 'EXPENSE'),
            amount: (r['amount'] as num).toInt(),
            note: Value((r['note'] as String?) ?? ''),
            occurredAt: DateTime.parse(r['occurred_at'] as String).toUtc(),
            mutationId: Value(r['mutation_id'] as String?),
            createdBy: Value(r['created_by'] as String?),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteCategory(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.budgetCategories)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.budgetCategories).insertOnConflictUpdate(
          BudgetCategoriesCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            name: r['name'] as String,
            priority: (r['priority'] as num).toInt(),
            monthlyLimit: Value((r['monthly_limit'] as num).toInt()),
            targetAmount: Value((r['target_amount'] as num?)?.toInt() ?? 0),
            categoryKind: Value((r['category_kind'] as String?) ?? 'EXPENSE'),
            iconKey: Value((r['icon_key'] as String?) ?? 'wallet'),
            sortOrder: Value((r['sort_order'] as num?)?.toInt() ?? 0),
            isActive: Value((r['is_active'] as bool?) ?? true),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteIncomeEntry(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.incomeEntries)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.incomeEntries).insertOnConflictUpdate(
          IncomeEntriesCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            sourceId: Value(r['source_id'] as String?),
            accountId: Value(r['account_id'] as String?),
            title: r['title'] as String,
            incomeType: r['income_type'] as String,
            periodMonth: r['period_month'] as String,
            status: Value((r['status'] as String?) ?? 'ESTIMATED'),
            amount: (r['amount'] as num).toInt(),
            receivedAt: Value(
              r['received_at'] != null
                  ? DateTime.parse(r['received_at'] as String).toUtc()
                  : null,
            ),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteIncomeSource(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.incomeSources)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.incomeSources).insertOnConflictUpdate(
          IncomeSourcesCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            name: r['name'] as String,
            incomeType: r['income_type'] as String,
            recurrence: r['recurrence'] as String,
            estimatedAmount: Value((r['estimated_amount'] as num?)?.toInt() ?? 0),
            isActive: Value((r['is_active'] as bool?) ?? true),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteBillTemplate(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();

    final existing = await (db.select(db.billTemplates)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteLww(
          localUpdatedAt: existing.updatedAt,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.billTemplates).insertOnConflictUpdate(
          BillTemplatesCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            categoryId: Value(r['category_id'] as String?),
            title: r['title'] as String,
            estimatedAmount: Value((r['estimated_amount'] as num?)?.toInt() ?? 0),
            billKind: Value((r['bill_kind'] as String?) ?? 'REGULAR'),
            totalPayoffAmount: Value((r['total_payoff_amount'] as num?)?.toInt()),
            paidTotalAmount: Value((r['paid_total_amount'] as num?)?.toInt() ?? 0),
            scheduleType: r['schedule_type'] as String,
            dueDay: Value((r['due_day'] as num?)?.toInt()),
            dueWeekday: Value((r['due_weekday'] as num?)?.toInt()),
            dueDate: Value(
              r['due_date'] != null
                  ? DateTime.parse(r['due_date'] as String).toUtc()
                  : null,
            ),
            reminderHour: Value((r['reminder_hour'] as num?)?.toInt() ?? 8),
            reminderMinute: Value((r['reminder_minute'] as num?)?.toInt() ?? 0),
            isActive: Value((r['is_active'] as bool?) ?? true),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  Future<void> _mergeRemoteBillInstance(Map<String, dynamic> r) async {
    final id = r['id'] as String?;
    if (id == null) return;
    final remoteUpdated = DateTime.parse(r['updated_at'] as String).toUtc();
    final remoteStatus = (r['status'] as String?) ?? 'UPCOMING';

    final existing = await (db.select(db.billInstances)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();

    if (existing != null &&
        !SyncConflictResolver.shouldApplyRemoteBillInstance(
          localStatus: existing.status,
          localUpdatedAt: existing.updatedAt,
          remoteStatus: remoteStatus,
          remoteUpdatedAt: remoteUpdated,
        )) {
      return;
    }

    await db.into(db.billInstances).insertOnConflictUpdate(
          BillInstancesCompanion.insert(
            id: id,
            householdId: r['household_id'] as String,
            templateId: r['template_id'] as String,
            categoryId: Value(r['category_id'] as String?),
            title: r['title'] as String,
            estimatedAmount: Value((r['estimated_amount'] as num).toInt()),
            periodKey: r['period_key'] as String,
            dueAt: DateTime.parse(r['due_at'] as String).toUtc(),
            status: Value(remoteStatus),
            snoozedUntil: Value(
              r['snoozed_until'] != null
                  ? DateTime.parse(r['snoozed_until'] as String).toUtc()
                  : null,
            ),
            paidTransactionId: Value(r['paid_transaction_id'] as String?),
            updatedBy: Value(r['updated_by'] as String?),
            updatedAt: Value(remoteUpdated),
            deletedAt: Value(
              r['deleted_at'] != null
                  ? DateTime.parse(r['deleted_at'] as String).toUtc()
                  : null,
            ),
          ),
        );
  }

  void _emitPhase(SyncEnginePhase phase) {
    if (!_phaseController.isClosed) {
      _phaseController.add(phase);
    }
  }

  Future<void> dispose() async {
    await _connectivitySub?.cancel();
    await _authSub?.cancel();
    await _realtimeChannel?.unsubscribe();
    await _phaseController.close();
  }
}
