import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import '../../features/achievements/domain/emotional_notification_policy.dart';
import '../database/app_database.dart';
import '../database/daos/household_dao.dart';
import 'notification_service.dart';

const String _inactivityTaskUniqueName = 'zaynaku_daily_inactivity_check';
const String _inactivityTaskName = 'zaynakuInactivityCheck';

@pragma('vm:entry-point')
void zaynakuWorkmanagerDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      if (taskName == _inactivityTaskName ||
          taskName == Workmanager.iOSBackgroundTask) {
        await BackgroundScheduler.runInactivityCheckNow();
      }
    } catch (e) {
      debugPrint('zaynakuWorkmanagerDispatcher error: $e');
    }
    return true;
  });
}

abstract final class BackgroundScheduler {
  static Future<void> initializeAndRegister() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;

    await Workmanager().initialize(zaynakuWorkmanagerDispatcher);
    await Workmanager().registerPeriodicTask(
      _inactivityTaskUniqueName,
      _inactivityTaskName,
      frequency: const Duration(hours: 12),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  /// Evaluates user inactivity against Quiet Hours & 48h cooldown.
  static Future<SadReminderDecision> runInactivityCheckNow({
    AppDatabase? database,
    DateTime? localNow,
    bool sendNotification = true,
  }) async {
    final db = database ?? AppDatabase();
    final shouldCloseDb = database == null;
    try {
      final prefs = await db.achievementDao.getNotificationPreferences();
      final lastActivityRaw =
          await db.householdDao.getMeta(HouseholdDao.metaLastActivityDate);
      final lastSadRaw =
          await db.householdDao.getMeta(HouseholdDao.metaLastSadNotifAt);

      final lastActivityUtc =
          lastActivityRaw != null ? DateTime.tryParse(lastActivityRaw) : null;
      final lastSadUtc =
          lastSadRaw != null ? DateTime.tryParse(lastSadRaw) : null;

      final now = localNow ?? DateTime.now();
      final decision = EmotionalNotificationPolicy.evaluateInactivity(
        localNow: now,
        lastActivityUtc: lastActivityUtc,
        lastSadNotifUtc: lastSadUtc,
        sadReminderEnabled: prefs.sadReminderEnabled,
        quietStartMinutes: prefs.quietStartMinutes,
        quietEndMinutes: prefs.quietEndMinutes,
      );

      if (sendNotification && decision.level != SadReminderLevel.none) {
        await NotificationService.showSadInactivityNotificationStatic(
          decision: decision,
        );
        await db.householdDao.setMeta(
          HouseholdDao.metaLastSadNotifAt,
          now.toUtc().toIso8601String(),
        );
      }
      return decision;
    } finally {
      if (shouldCloseDb) {
        await db.close();
      }
    }
  }
}
