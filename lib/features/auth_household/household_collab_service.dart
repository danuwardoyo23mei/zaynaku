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

  Future<void> signInWithEmail({
    required String email,
    required String password,
    required bool isSignUp,
  }) async {
    final client = _supabase;
    if (client == null) {
      throw StateError('Supabase belum dikonfigurasi pada build ini.');
    }

    if (isSignUp) {
      await client.auth.signUp(email: email.trim(), password: password);
    } else {
      await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    }

    if (client.auth.currentUser != null) {
      final activeHhId = await db.householdDao.getMeta(
        HouseholdDao.metaActiveHouseholdId,
      );
      if (activeHhId != null && activeHhId.isNotEmpty) {
        await syncService.start(activeHhId);
      }
    }
  }

  Future<void> signOut() async {
    await syncService.stopRealtime();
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

    final joinedHouseholdId = await client.rpc<String>(
      'join_household_by_invite_code',
      params: {
        'p_invite_code': inviteCode.trim().toUpperCase(),
        'p_display_name': displayName.trim(),
      },
    );

    await db.householdDao.switchActiveHousehold(
      householdId: joinedHouseholdId,
      userId: user.id,
      displayName: displayName,
    );
    await syncService.pullFullHouseholdSnapshot(joinedHouseholdId);
    await syncService.start(joinedHouseholdId);
    return joinedHouseholdId;
  }
}
