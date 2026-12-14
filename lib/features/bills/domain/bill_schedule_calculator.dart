import 'package:intl/intl.dart';

/// Pure date/schedule math for ONCE, WEEKLY, and MONTHLY recurring bills.
abstract final class BillScheduleCalculator {
  /// Clamps `dueDay` (1..31) to the last valid day of `(year, month)`.
  static DateTime clampMonthlyDate({
    required int year,
    required int month,
    required int dueDay,
    required int hour,
    required int minute,
  }) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final clampedDay = dueDay.clamp(1, daysInMonth);
    return DateTime(year, month, clampedDay, hour, minute);
  }

  /// Computes the active due date for the current or next occurrence from `now`.
  static DateTime computeNextDueAt({
    required String scheduleType, // ONCE | WEEKLY | MONTHLY
    DateTime? onceDate,
    int? dueWeekday, // 1=Mon .. 7=Sun
    int? dueDay, // 1..31
    int hour = 8,
    int minute = 0,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();

    switch (scheduleType) {
      case 'ONCE':
        final base = onceDate ?? ref;
        return DateTime(base.year, base.month, base.day, hour, minute);

      case 'WEEKLY':
        final targetWeekday = (dueWeekday ?? ref.weekday).clamp(1, 7);
        final todayAtTime = DateTime(ref.year, ref.month, ref.day, hour, minute);
        var diffDays = (targetWeekday - ref.weekday) % 7;
        if (diffDays < 0) diffDays += 7;
        var candidate = todayAtTime.add(Duration(days: diffDays));
        if (diffDays == 0 && candidate.isBefore(ref)) {
          candidate = candidate.add(const Duration(days: 7));
        }
        return candidate;

      case 'MONTHLY':
      default:
        final day = (dueDay ?? ref.day).clamp(1, 31);
        var candidate = clampMonthlyDate(
          year: ref.year,
          month: ref.month,
          dueDay: day,
          hour: hour,
          minute: minute,
        );
        // Only roll to next month if the due date for this month is already strictly in the past by > 1 day;
        // if due today (even past hour), keep today's period so the user still sees this month's bill!
        final startOfToday = DateTime(ref.year, ref.month, ref.day);
        if (candidate.isBefore(startOfToday)) {
          final nextMonth = DateTime(ref.year, ref.month + 1, 1);
          candidate = clampMonthlyDate(
            year: nextMonth.year,
            month: nextMonth.month,
            dueDay: day,
            hour: hour,
            minute: minute,
          );
        }
        return candidate;
    }
  }

  /// Computes the succeeding occurrence after a given `currentDueAt` (e.g. after paying).
  static DateTime computeFollowingDueAt({
    required String scheduleType,
    required DateTime currentDueAt,
    int? dueDay,
    int hour = 8,
    int minute = 0,
  }) {
    switch (scheduleType) {
      case 'WEEKLY':
        return currentDueAt.add(const Duration(days: 7));
      case 'MONTHLY':
        final nextMonth = DateTime(currentDueAt.year, currentDueAt.month + 1, 1);
        return clampMonthlyDate(
          year: nextMonth.year,
          month: nextMonth.month,
          dueDay: (dueDay ?? currentDueAt.day).clamp(1, 31),
          hour: hour,
          minute: minute,
        );
      case 'ONCE':
      default:
        return currentDueAt;
    }
  }

  static String periodKeyFor({
    required String scheduleType,
    required DateTime dueAt,
  }) {
    return switch (scheduleType) {
      'MONTHLY' => DateFormat('yyyy-MM').format(dueAt),
      _ => DateFormat('yyyy-MM-dd').format(dueAt),
    };
  }

  /// Deterministic positive 31-bit notification ID derived from `billInstanceId`.
  static int notificationIdFor(String billInstanceId) {
    var hash = 0x811c9dc5;
    for (final code in billInstanceId.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }
}
