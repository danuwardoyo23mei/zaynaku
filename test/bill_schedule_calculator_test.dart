import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/features/bills/domain/bill_schedule_calculator.dart';

void main() {
  test('MONTHLY dueDay 31 clamps cleanly in February and April', () {
    final febNonLeap = BillScheduleCalculator.clampMonthlyDate(
      year: 2026,
      month: 2,
      dueDay: 31,
      hour: 8,
      minute: 30,
    );
    expect(febNonLeap, DateTime(2026, 2, 28, 8, 30));

    final febLeap = BillScheduleCalculator.clampMonthlyDate(
      year: 2028,
      month: 2,
      dueDay: 31,
      hour: 8,
      minute: 30,
    );
    expect(febLeap, DateTime(2028, 2, 29, 8, 30));

    final april = BillScheduleCalculator.clampMonthlyDate(
      year: 2026,
      month: 4,
      dueDay: 31,
      hour: 9,
      minute: 0,
    );
    expect(april, DateTime(2026, 4, 30, 9, 0));
  });

  test('WEEKLY schedule advances 7 days if target time today already passed', () {
    // 2026-12-14 is Monday (weekday = 1)
    final mondayAfternoon = DateTime(2026, 12, 14, 15, 0);
    final next = BillScheduleCalculator.computeNextDueAt(
      scheduleType: 'WEEKLY',
      dueWeekday: DateTime.monday,
      hour: 8,
      minute: 0,
      now: mondayAfternoon,
    );
    expect(next, DateTime(2026, 12, 21, 8, 0));
  });

  test('ONCE schedule keeps exact date and reminder time', () {
    final once = BillScheduleCalculator.computeNextDueAt(
      scheduleType: 'ONCE',
      onceDate: DateTime(2026, 12, 25),
      hour: 10,
      minute: 15,
      now: DateTime(2026, 12, 14, 8, 0),
    );
    expect(once, DateTime(2026, 12, 25, 10, 15));
  });

  test('notificationIdFor is deterministic and positive 31-bit integer', () {
    final id1 = BillScheduleCalculator.notificationIdFor('bill-abc-123');
    final id2 = BillScheduleCalculator.notificationIdFor('bill-abc-123');
    expect(id1, equals(id2));
    expect(id1, greaterThan(0));
  });
}
