import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../features/achievements/domain/achievement_calculator.dart';
import '../app_database.dart';
import 'household_dao.dart';

part 'achievement_dao.g.dart';

class NotificationPreferences {
  const NotificationPreferences({
    this.celebrationEnabled = true,
    this.sadReminderEnabled = true,
    this.quietStartMinutes = 21 * 60 + 30, // 21:30
    this.quietEndMinutes = 7 * 60 + 30, // 07:30
  });

  final bool celebrationEnabled;
  final bool sadReminderEnabled;
  final int quietStartMinutes;
  final int quietEndMinutes;
}

@DriftAccessor(tables: [Achievements, LocalMeta])
class AchievementDao extends DatabaseAccessor<AppDatabase>
    with _$AchievementDaoMixin {
  AchievementDao(super.db);

  static const _uuid = Uuid();

  /// Persists evaluated targets and returns ONLY those newly unlocked right now.
  Future<List<AchievementEvaluation>> syncEvaluatedAchievements({
    required String householdId,
    required List<AchievementEvaluation> evaluations,
  }) async {
    final newlyUnlocked = <AchievementEvaluation>[];
    final now = DateTime.now().toUtc();

    await transaction(() async {
      for (final item in evaluations) {
        final existing = await (select(achievements)
              ..where(
                (t) =>
                    t.householdId.equals(householdId) &
                    t.periodType.equals(item.periodType) &
                    t.periodKey.equals(item.periodKey) &
                    t.code.equals(item.code),
              ))
            .getSingleOrNull();

        final nextStatus = item.isAchieved ? 'ACHIEVED' : 'IN_PROGRESS';

        if (existing == null) {
          await into(achievements).insert(
            AchievementsCompanion.insert(
              id: _uuid.v4(),
              householdId: householdId,
              periodType: item.periodType,
              periodKey: item.periodKey,
              code: item.code,
              status: Value(nextStatus),
              progressValue: Value(item.progress),
              targetValue: Value(item.target),
              achievedAt: Value(item.isAchieved ? now : null),
              updatedAt: Value(now),
            ),
          );
          if (item.isAchieved) {
            newlyUnlocked.add(item);
          }
        } else {
          final wasAchieved = existing.status == 'ACHIEVED';
          await (update(achievements)..where((t) => t.id.equals(existing.id)))
              .write(
            AchievementsCompanion(
              status: Value(nextStatus),
              progressValue: Value(item.progress),
              targetValue: Value(item.target),
              achievedAt: Value(
                item.isAchieved ? (existing.achievedAt ?? now) : null,
              ),
              updatedAt: Value(now),
            ),
          );
          if (!wasAchieved && item.isAchieved) {
            newlyUnlocked.add(item);
          }
        }
      }
    });

    return newlyUnlocked;
  }

  Future<NotificationPreferences> getNotificationPreferences() async {
    final rows = await select(localMeta).get();
    final map = {for (final r in rows) r.key: r.value};
    return NotificationPreferences(
      celebrationEnabled:
          map[HouseholdDao.metaNotifCelebrationEnabled] != 'false',
      sadReminderEnabled: map[HouseholdDao.metaNotifSadEnabled] != 'false',
      quietStartMinutes:
          int.tryParse(map[HouseholdDao.metaQuietStartMinutes] ?? '') ??
              (21 * 60 + 30),
      quietEndMinutes:
          int.tryParse(map[HouseholdDao.metaQuietEndMinutes] ?? '') ??
              (7 * 60 + 30),
    );
  }

  Future<void> saveNotificationPreferences(NotificationPreferences prefs) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await _putMeta(
        HouseholdDao.metaNotifCelebrationEnabled,
        '${prefs.celebrationEnabled}',
        now,
      );
      await _putMeta(
        HouseholdDao.metaNotifSadEnabled,
        '${prefs.sadReminderEnabled}',
        now,
      );
      await _putMeta(
        HouseholdDao.metaQuietStartMinutes,
        '${prefs.quietStartMinutes}',
        now,
      );
      await _putMeta(
        HouseholdDao.metaQuietEndMinutes,
        '${prefs.quietEndMinutes}',
        now,
      );
    });
  }

  Future<void> _putMeta(String key, String value, DateTime utcNow) async {
    await into(localMeta).insertOnConflictUpdate(
      LocalMetaCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(utcNow),
      ),
    );
  }
}
