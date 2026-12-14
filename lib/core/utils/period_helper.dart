import 'package:intl/intl.dart';

/// Helpers for computing household budget periods (`YYYY-MM`) based on `monthStartDay`.
abstract final class PeriodHelper {
  static String currentPeriodMonth({DateTime? now, int monthStartDay = 1}) {
    final target = now ?? DateTime.now();
    final clampedStart = monthStartDay.clamp(1, 28);
    if (clampedStart == 1 || target.day >= clampedStart) {
      return DateFormat('yyyy-MM').format(DateTime(target.year, target.month));
    }
    final prevMonth = DateTime(target.year, target.month - 1);
    return DateFormat('yyyy-MM').format(prevMonth);
  }

  static (DateTime start, DateTime endExclusive) periodRange(
    String periodMonth, {
    int monthStartDay = 1,
  }) {
    final parts = periodMonth.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final clampedStart = monthStartDay.clamp(1, 28);
    final start = DateTime(year, month, clampedStart);
    final endExclusive = DateTime(year, month + 1, clampedStart);
    return (start, endExclusive);
  }

  static String formatPeriodLabel(String periodMonth) {
    final parts = periodMonth.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    return DateFormat('MMMM yyyy', 'id_ID').format(DateTime(year, month));
  }

  static String dateKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
}
