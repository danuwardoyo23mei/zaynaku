import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_env.dart';
import '../../core/database/app_database.dart';
import '../../core/database/daos/household_dao.dart';
import '../../core/sync/sync_service.dart';

class HouseholdCollabService {
  HouseholdCollabService({
    required this.db,
    required this.syncService,
    SupabaseClient? supabase,
  }) : _supabase = supabase;

  final AppDatabase db;
  final SyncService syncService;
  final SupabaseClient? _supabase;

  bool get isCloudConfigured => AppEnv.isCloudSyncConfigured && _supabase != null;
  User? get currentUser => _supabase?.auth.currentUser;

  Future<String?> signInWithEmail({
    required String email,
    required String password,
    required bool isSignUp,
  }) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('Supabase belum dikonfigurasi pada build ini.');
    }

    syncService.setAuthSyncPaused(true);
    try {
      if (isSignUp) {
        await client.auth.signUp(email: email.trim(), password: password);
      } else {
        await client.auth.signInWithPassword(
          email: email.trim(),
          password: password,
        );
      }

      if (client.auth.currentUser != null) {
        final restoredId = await restoreCloudHouseholdForCurrentUser();
        if (restoredId != null) {
          return restoredId;
        }

        final activeHhId = await db.householdDao.getMeta(
          HouseholdDao.metaActiveHouseholdId,
        );
        if (activeHhId != null && activeHhId.isNotEmpty) {
          await syncService.start(activeHhId);
        }
      }
      return null;
    } finally {
      syncService.setAuthSyncPaused(false);
    }
  }

  /// Looks up the signed-in user's existing cloud household in Supabase and restores
  /// all household data, settings, and members locally (used after reinstall / login).
  Future<String?> restoreCloudHouseholdForCurrentUser() async {
    final client = _supabase;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return null;

    final membership = await client
        .from('household_members')
        .select('household_id, display_name')
        .eq('user_id', user.id)
        .order('joined_at', ascending: false)
        .limit(1)
        .maybeSingle();

    if (membership == null) return null;
    final cloudHouseholdId = membership['household_id'] as String?;
    if (cloudHouseholdId == null || cloudHouseholdId.isEmpty) return null;

    final cloudDisplayName = (membership['display_name'] as String?)?.trim();
    final currentLocalId = await db.householdDao.getMeta(
      HouseholdDao.metaActiveHouseholdId,
    );

    // Pull full snapshot BEFORE switching active household so all rows exist
    // locally as soon as the UI switches to `cloudHouseholdId`.
    await syncService.pullFullHouseholdSnapshot(cloudHouseholdId);

    if (currentLocalId != cloudHouseholdId) {
      await db.householdDao.switchToCloudHouseholdAndCleanGuest(
        oldGuestHouseholdId: currentLocalId,
        cloudHouseholdId: cloudHouseholdId,
        cloudUserId: user.id,
        displayName: cloudDisplayName,
      );
    } else {
      await db.householdDao.switchActiveHousehold(
        householdId: cloudHouseholdId,
        userId: user.id,
        displayName: cloudDisplayName,
      );
    }

    await syncService.start(cloudHouseholdId);
    return cloudHouseholdId;
  }

  Future<void> signOut() async {
    await syncService.stopRealtime();
    await db.householdDao.clearSavedMemberDisplayName();
    await _supabase?.auth.signOut();
  }

  /// Creates a cloud household from the current offline guest data and uploads everything.
  Future<String> upgradeGuestHouseholdToCloud({
    required String currentLocalHouseholdId,
    required String householdName,
    required String displayName,
    required int monthStartDay,
  }) async {
    final client = _supabase;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Silakan login terlebih dahulu untuk sinkronisasi keluarga.');
    }

    syncService.setAuthSyncPaused(true);
    try {
      final newHouseholdId = await client.rpc<String>(
        'create_household_with_owner',
        params: {
          'p_name': householdName.trim(),
          'p_display_name': displayName.trim(),
          'p_month_start_day': monthStartDay.clamp(1, 28),
        },
      );

      final row = await client
          .from('households')
          .select('invite_code')
          .eq('id', newHouseholdId)
          .single();
      final inviteCode = row['invite_code'] as String;

      final memberRow = await client
          .from('household_members')
          .select('id')
          .eq('household_id', newHouseholdId)
          .eq('user_id', user.id)
          .maybeSingle();
      final serverMemberId = memberRow?['id'] as String?;

      await db.householdDao.migrateLocalGuestToCloudHousehold(
        oldHouseholdId: currentLocalHouseholdId,
        newHouseholdId: newHouseholdId,
        newInviteCode: inviteCode,
        cloudUserId: user.id,
        displayName: displayName,
        serverMemberId: serverMemberId,
      );

      await syncService.start(newHouseholdId);
      await syncService.flushOutbox();
      return newHouseholdId;
    } finally {
      syncService.setAuthSyncPaused(false);
    }
  }

  /// Joins a partner's existing cloud household using their 6-character invite code.
  Future<String> joinByInviteCode({
    required String inviteCode,
    required String displayName,
  }) async {
    final client = _supabase;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Silakan login terlebih dahulu.');
    }

    final cleanDisplayName = displayName.trim();
    if (cleanDisplayName.isEmpty) {
      throw StateError('Masukkan nama panggilan Anda terlebih dahulu.');
    }

    syncService.setAuthSyncPaused(true);
    try {
      final joinedHouseholdId = await client.rpc<String>(
        'join_household_by_invite_code',
        params: {
          'p_invite_code': inviteCode.trim().toUpperCase(),
          'p_display_name': cleanDisplayName,
        },
      );

      // Ensure display_name is also updated if this user had previously joined
      // the same household with an older name (since the RPC uses ON CONFLICT DO NOTHING).
      await client
          .from('household_members')
          .update({
            'display_name': cleanDisplayName,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('household_id', joinedHouseholdId)
          .eq('user_id', user.id);

      await syncService.pullFullHouseholdSnapshot(joinedHouseholdId);

      final currentLocalId = await db.householdDao.getMeta(
        HouseholdDao.metaActiveHouseholdId,
      );
      await db.householdDao.switchToCloudHouseholdAndCleanGuest(
        oldGuestHouseholdId: currentLocalId,
        cloudHouseholdId: joinedHouseholdId,
        cloudUserId: user.id,
        displayName: cleanDisplayName,
      );

      await syncService.start(joinedHouseholdId);
      return joinedHouseholdId;
    } finally {
      syncService.setAuthSyncPaused(false);
    }
  }
}
