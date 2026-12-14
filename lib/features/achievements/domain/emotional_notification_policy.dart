enum SadReminderLevel { none, gentle, sad }

class SadReminderDecision {
  const SadReminderDecision({
    required this.level,
    required this.inactiveDays,
    required this.title,
    required this.body,
  });

  static const none = SadReminderDecision(
    level: SadReminderLevel.none,
    inactiveDays: 0,
    title: '',
    body: '',
  );

  final SadReminderLevel level;
  final int inactiveDays;
  final String title;
  final String body;
}

abstract final class EmotionalNotificationPolicy {
  /// Supports overnight quiet ranges such as 21:30 (1290) to 07:30 (450).
  static bool isWithinQuietHours({
    required DateTime localNow,
    required int quietStartMinutes,
    required int quietEndMinutes,
  }) {
    final nowMinutes = localNow.hour * 60 + localNow.minute;
    if (quietStartMinutes == quietEndMinutes) return false;
    if (quietStartMinutes < quietEndMinutes) {
      return nowMinutes >= quietStartMinutes && nowMinutes < quietEndMinutes;
    }
    // Overnight range (e.g. 21:30 -> 07:30)
    return nowMinutes >= quietStartMinutes || nowMinutes < quietEndMinutes;
  }

  static SadReminderDecision evaluateInactivity({
    required DateTime localNow,
    required DateTime? lastActivityUtc,
    required DateTime? lastSadNotifUtc,
    required bool sadReminderEnabled,
    required int quietStartMinutes,
    required int quietEndMinutes,
  }) {
    if (!sadReminderEnabled || lastActivityUtc == null) {
      return SadReminderDecision.none;
    }

    if (isWithinQuietHours(
      localNow: localNow,
      quietStartMinutes: quietStartMinutes,
      quietEndMinutes: quietEndMinutes,
    )) {
      return SadReminderDecision.none;
    }

    // 48-hour cooldown to prevent nagging.
    if (lastSadNotifUtc != null) {
      final hoursSinceLastSad =
          localNow.toUtc().difference(lastSadNotifUtc).inHours;
      if (hoursSinceLastSad < 48) {
        return SadReminderDecision.none;
      }
    }

    final inactiveDays =
        localNow.difference(lastActivityUtc.toLocal()).inDays;

    if (inactiveDays >= 4) {
      return SadReminderDecision(
        level: SadReminderLevel.sad,
        inactiveDays: inactiveDays,
        title: 'Zaynaku sedih nih... :(',
        body:
            'Sudah $inactiveDays hari belum ada catatan keuangan keluarga. Yuk update 5 detik atau tandai nihil pengeluaran hari ini ya.',
      );
    }

    if (inactiveDays >= 2) {
      return SadReminderDecision(
        level: SadReminderLevel.gentle,
        inactiveDays: inactiveDays,
        title: 'Zaynaku kangen catatanmu...',
        body:
            'Sudah $inactiveDays hari belum ada update. Biar laporan bulan ini tetap akurat, yuk catat sebentar.',
      );
    }

    return SadReminderDecision.none;
  }
}
