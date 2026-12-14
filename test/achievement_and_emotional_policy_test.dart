import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/database/daos/achievement_dao.dart';
import 'package:zaynaku/core/database/daos/household_dao.dart';
import 'package:zaynaku/core/notifications/background_scheduler.dart';
import 'package:zaynaku/core/utils/period_helper.dart';
import 'package:zaynaku/features/achievements/domain/achievement_calculator.dart';
import 'package:zaynaku/features/achievements/domain/emotional_notification_policy.dart';
import 'package:zaynaku/features/budget/domain/waterfall_calculator.dart';

void main() {
  test('EmotionalNotificationPolicy enforces Quiet Hours, 48h cooldown, and gentle/sad tiers', () {
    final threeDaysAgoUtc = DateTime(2026, 12, 11, 10, 0).toUtc();

    // 1. Inside overnight Quiet Hours (22:15) -> none
    final quietDecision = EmotionalNotificationPolicy.evaluateInactivity(
      localNow: DateTime(2026, 12, 14, 22, 15),
      lastActivityUtc: threeDaysAgoUtc,
      lastSadNotifUtc: null,
      sadReminderEnabled: true,
      quietStartMinutes: 21 * 60 + 30,
      quietEndMinutes: 7 * 60 + 30,
    );
    expect(quietDecision.level, SadReminderLevel.none);

    // 2. Daytime after 3 days -> gentle
    final gentleDecision = EmotionalNotificationPolicy.evaluateInactivity(
      localNow: DateTime(2026, 12, 14, 10, 0),
      lastActivityUtc: threeDaysAgoUtc,
      lastSadNotifUtc: null,
      sadReminderEnabled: true,
      quietStartMinutes: 21 * 60 + 30,
      quietEndMinutes: 7 * 60 + 30,
    );
    expect(gentleDecision.level, SadReminderLevel.gentle);
    expect(gentleDecision.inactiveDays, 3);

    // 3. Within 48h cooldown -> none
    final cooldownDecision = EmotionalNotificationPolicy.evaluateInactivity(
      localNow: DateTime(2026, 12, 15, 10, 0),
      lastActivityUtc: threeDaysAgoUtc,
      lastSadNotifUtc: DateTime(2026, 12, 14, 10, 0).toUtc(),
      sadReminderEnabled: true,
      quietStartMinutes: 21 * 60 + 30,
      quietEndMinutes: 7 * 60 + 30,
    );
    expect(cooldownDecision.level, SadReminderLevel.none);

    // 4. After 5 days with no recent sad notif -> deep sad
    final sadDecision = EmotionalNotificationPolicy.evaluateInactivity(
      localNow: DateTime(2026, 12, 16, 10, 0),
      lastActivityUtc: threeDaysAgoUtc,
      lastSadNotifUtc: null,
      sadReminderEnabled: true,
      quietStartMinutes: 21 * 60 + 30,
      quietEndMinutes: 7 * 60 + 30,
    );
    expect(sadDecision.level, SadReminderLevel.sad);
    expect(sadDecision.inactiveDays, 5);
  });

  test('AchievementCalculator evaluates weekly streak & monthly discipline', () {
    final now = DateTime(2026, 12, 18, 12, 0); // Friday
    final activityKeys = {
      '2026-12-14',
      '2026-12-15',
      '2026-12-16',
      '2026-12-17',
      '2026-12-18',
    };
    const waterfall = WaterfallSummary(
      fixedReceived: 5000000,
      fixedEstimated: 0,
      variableReceived: 0,
      variableEstimated: 0,
      p1: PriorityTierSummary(priority: 1, budgetLimit: 3000000, spent: 2500000),
      p2: PriorityTierSummary(priority: 2, budgetLimit: 1000000, spent: 500000),
      p3: PriorityTierSummary(priority: 3, budgetLimit: 500000, spent: 200000),
      overBudgetCategories: [],
    );

    final evals = AchievementCalculator.evaluateAll(
      now: now,
      periodMonth: '2026-12',
      activityDateKeys: activityKeys,
      bills: [
        BillInstance(
          id: 'b1',
          householdId: 'hh-1',
          templateId: 't1',
          title: 'Listrik',
          estimatedAmount: 300000,
          periodKey: '2026-12',
          dueAt: DateTime(2026, 12, 15, 8, 0).toUtc(),
          status: 'PAID',
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
        ),
      ],
      waterfall: waterfall,
    );

    expect(
      evals.firstWhere((e) => e.code == AchievementCalculator.codeWeeklyStreak5).isAchieved,
      isTrue,
    );
    expect(
      evals.firstWhere((e) => e.code == AchievementCalculator.codeWeeklyZeroOverdue).isAchieved,
      isTrue,
    );
    expect(
      evals.firstWhere((e) => e.code == AchievementCalculator.codeMonthlyP1Safe).isAchieved,
      isTrue,
    );
    expect(
      evals.firstWhere((e) => e.code == AchievementCalculator.codeMonthlyCashflowPositive).isAchieved,
      isTrue,
    );
  });

  test('AchievementDao unlocks once and BackgroundScheduler resets after nihil day', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final hhId = await db.householdDao.ensureLocalHouseholdInitialized();

    // 1. Unlock once without duplicate celebrations
    const eval = AchievementEvaluation(
      code: AchievementCalculator.codeWeeklyStreak5,
      title: 'Disiplin Catat Mingguan',
      description: 'Test',
      periodType: 'WEEKLY',
      periodKey: '2026-12-14',
      progress: 5,
      target: 5,
      isAchieved: true,
    );
    final firstUnlock = await db.achievementDao.syncEvaluatedAchievements(
      householdId: hhId,
      evaluations: const [eval],
    );
    expect(firstUnlock.length, 1);

    final secondUnlock = await db.achievementDao.syncEvaluatedAchievements(
      householdId: hhId,
      evaluations: const [eval],
    );
    expect(secondUnlock, isEmpty);

    // 2. Notification preferences persistence
    await db.achievementDao.saveNotificationPreferences(
      const NotificationPreferences(
        celebrationEnabled: false,
        sadReminderEnabled: true,
      ),
    );
    final prefs = await db.achievementDao.getNotificationPreferences();
    expect(prefs.celebrationEnabled, isFalse);
    expect(prefs.sadReminderEnabled, isTrue);

    // 3. Inactivity check after 3 days vs after Nihil day
    final threeDaysAgo = DateTime(2026, 12, 11, 9, 0);
    await db.householdDao.setMeta(
      HouseholdDao.metaLastActivityDate,
      threeDaysAgo.toUtc().toIso8601String(),
    );

    final decisionBefore = await BackgroundScheduler.runInactivityCheckNow(
      database: db,
      localNow: DateTime(2026, 12, 14, 10, 0),
      sendNotification: false,
    );
    expect(decisionBefore.level, SadReminderLevel.gentle);

    await db.financeDao.recordNihilSpendingToday(
      now: DateTime(2026, 12, 14, 10, 5),
    );
    final decisionAfter = await BackgroundScheduler.runInactivityCheckNow(
      database: db,
      localNow: DateTime(2026, 12, 14, 10, 10),
      sendNotification: false,
    );
    expect(decisionAfter.level, SadReminderLevel.none);
    expect(
      await db.householdDao.getMeta(HouseholdDao.metaLastNihilDate),
      PeriodHelper.dateKey(DateTime(2026, 12, 14)),
    );
  });
}
