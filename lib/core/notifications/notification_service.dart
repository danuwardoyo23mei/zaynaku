import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../features/achievements/domain/achievement_calculator.dart';
import '../../features/achievements/domain/emotional_notification_policy.dart';
import '../../features/bills/domain/bill_schedule_calculator.dart';
import '../database/app_database.dart';
import '../utils/money_formatter.dart';

abstract final class NotificationIds {
  static const String billChannelId = 'zaynaku_bills_channel';
  static const String billChannelName = 'Pengingat Tagihan Keluarga';
  static const String billCategoryId = 'ZAYNAKU_BILL_ACTIONS';

  static const String celebrationChannelId = 'zaynaku_celebration_channel';
  static const String celebrationChannelName = 'Apresiasi Target Zaynaku';

  static const String empathyChannelId = 'zaynaku_empathy_channel';
  static const String empathyChannelName = 'Pengingat Kebiasaan Mencatat';
  static const String empathyCategoryId = 'ZAYNAKU_EMPATHY_ACTIONS';

  static const int sadReminderNotificationId = 900001;

  static const String actionSnooze = 'action_snooze';
  static const String actionUnpaid = 'action_unpaid';
  static const String actionNihilToday = 'action_nihil_today';
}

/// Top-level background entrypoint for Android/iOS notification action buttons
/// ("Input Nanti", "Belum Ada Pembayaran", and "Hari Ini Nihil Pengeluaran").
@pragma('vm:entry-point')
Future<void> zaynakuNotificationBackgroundHandler(
  NotificationResponse response,
) async {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return;

  final data = _decodePayload(payload);
  if (data == null) return;

  tz_data.initializeTimeZones();
  final db = AppDatabase();
  try {
    final type = data['type'] as String?;
    if (type == 'empathy' &&
        response.actionId == NotificationIds.actionNihilToday) {
      await db.financeDao.recordNihilSpendingToday();
      await FlutterLocalNotificationsPlugin().cancel(
        NotificationIds.sadReminderNotificationId,
      );
      return;
    }

    final billInstanceId = data['billInstanceId'] as String?;
    if (billInstanceId != null && billInstanceId.isNotEmpty) {
      await NotificationService.handleActionStatic(
        db: db,
        actionId: response.actionId,
        billInstanceId: billInstanceId,
      );
    }
  } finally {
    await db.close();
  }
}

Map<String, dynamic>? _decodePayload(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}

class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final _billTapController = StreamController<String>.broadcast();
  final _quickInputTapController = StreamController<void>.broadcast();
  final Map<String, String> _syncedBillSignatures = {};
  Future<void> _billSyncChain = Future<void>.value();
  bool _initialized = false;
  AppDatabase? _attachedDb;

  Stream<String> get billTapStream => _billTapController.stream;
  Stream<void> get quickInputTapStream => _quickInputTapController.stream;

  Future<({String? launchBillId, bool openQuickInput})> initialize(
    AppDatabase db,
  ) async {
    _attachedDb = db;
    if (_initialized) {
      return (launchBillId: null, openQuickInput: false);
    }

    tz_data.initializeTimeZones();
    _ensureSafeLocalTimezone();

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    final darwinInit = DarwinInitializationSettings(
      notificationCategories: [
        DarwinNotificationCategory(
          NotificationIds.billCategoryId,
          actions: [
            DarwinNotificationAction.plain(
              NotificationIds.actionSnooze,
              'Input Nanti',
            ),
            DarwinNotificationAction.plain(
              NotificationIds.actionUnpaid,
              'Belum Ada Pembayaran',
            ),
          ],
        ),
        DarwinNotificationCategory(
          NotificationIds.empathyCategoryId,
          actions: [
            DarwinNotificationAction.plain(
              NotificationIds.actionNihilToday,
              'Hari Ini Nihil Pengeluaran',
            ),
          ],
        ),
      ],
    );

    final initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onForegroundResponse,
      onDidReceiveBackgroundNotificationResponse:
          zaynakuNotificationBackgroundHandler,
    );

    await _createAndroidChannels();
    _initialized = true;

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      final resp = launchDetails!.notificationResponse;
      if (resp != null && (resp.actionId == null || resp.actionId!.isEmpty)) {
        final data = _decodePayload(resp.payload ?? '');
        final type = data?['type'] as String?;
        if (type == 'empathy') {
          return (launchBillId: null, openQuickInput: true);
        }
        return (
          launchBillId: data?['billInstanceId'] as String?,
          openQuickInput: false,
        );
      }
    }
    return (launchBillId: null, openQuickInput: false);
  }

  Future<void> _createAndroidChannels() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl == null) return;

    await androidImpl.createNotificationChannel(
      const AndroidNotificationChannel(
        NotificationIds.billChannelId,
        NotificationIds.billChannelName,
        description:
            'Notifikasi jatuh tempo tagihan dengan tombol Input Nanti & Belum Ada Pembayaran',
        importance: Importance.high,
      ),
    );

    await androidImpl.createNotificationChannel(
      const AndroidNotificationChannel(
        NotificationIds.celebrationChannelId,
        NotificationIds.celebrationChannelName,
        description:
            'Notifikasi apresiasi saat target disiplin mingguan atau bulanan tercapai',
        importance: Importance.defaultImportance,
      ),
    );

    await androidImpl.createNotificationChannel(
      const AndroidNotificationChannel(
        NotificationIds.empathyChannelId,
        NotificationIds.empathyChannelName,
        description:
            'Pengingat lembut saat lama tidak mencatat transaksi keuangan keluarga',
        importance: Importance.defaultImportance,
      ),
    );
  }

  Future<void> requestPermissions() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
    await androidImpl?.requestExactAlarmsPermission();

    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
  }

  Future<void> showCelebrationNotification(
    AchievementEvaluation achievement,
  ) async {
    if (kIsWeb || !_initialized) return;
    final id = BillScheduleCalculator.notificationIdFor(
      'celebration:${achievement.periodKey}:${achievement.code}',
    );
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationIds.celebrationChannelId,
        NotificationIds.celebrationChannelName,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(),
    );

    try {
      await _plugin.show(
        id,
        'Hebat! ${achievement.title} Tercapai',
        'Disiplin keuangan keluargamu membuahkan hasil. ${achievement.description}',
        details,
        payload: jsonEncode({'type': 'celebration', 'code': achievement.code}),
      );
    } catch (e) {
      debugPrint('showCelebrationNotification error: $e');
    }
  }

  static Future<void> showSadInactivityNotificationStatic({
    required SadReminderDecision decision,
    FlutterLocalNotificationsPlugin? plugin,
  }) async {
    if (decision.level == SadReminderLevel.none) return;
    final activePlugin = plugin ?? FlutterLocalNotificationsPlugin();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationIds.empathyChannelId,
        NotificationIds.empathyChannelName,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        actions: [
          AndroidNotificationAction(
            NotificationIds.actionNihilToday,
            'Hari Ini Nihil Pengeluaran',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: NotificationIds.empathyCategoryId,
      ),
    );

    try {
      await activePlugin.show(
        NotificationIds.sadReminderNotificationId,
        decision.title,
        decision.body,
        details,
        payload: jsonEncode({'type': 'empathy'}),
      );
    } catch (e) {
      debugPrint('showSadInactivityNotificationStatic error: $e');
    }
  }

  Future<void> scheduleBillNotification(BillInstance instance) async {
    if (kIsWeb || !_initialized) return;
    if (instance.status == 'PAID' || instance.deletedAt != null) {
      await cancelBillNotification(instance.id);
      return;
    }

    final targetTime = instance.status == 'SNOOZED' &&
            instance.snoozedUntil != null
        ? instance.snoozedUntil!.toLocal()
        : instance.dueAt.toLocal();

    final now = DateTime.now();
    final effectiveTime = targetTime.isAfter(now)
        ? targetTime
        : now.add(const Duration(seconds: 15));

    await scheduleAt(
      plugin: _plugin,
      instance: instance,
      scheduledLocal: effectiveTime,
    );
  }

  Future<void> cancelBillNotification(String billInstanceId) async {
    if (kIsWeb || !_initialized) return;
    final id = BillScheduleCalculator.notificationIdFor(billInstanceId);
    try {
      await _plugin.cancel(id);
    } catch (e) {
      debugPrint('cancelBillNotification error: $e');
    }
  }

  Future<void> syncBillNotifications(List<BillInstance> instances) {
    if (kIsWeb || !_initialized) return Future<void>.value();
    final snapshot = List<BillInstance>.unmodifiable(instances);
    _billSyncChain = _billSyncChain.then(
      (_) => _runSyncBillNotifications(snapshot),
      onError: (_) => _runSyncBillNotifications(snapshot),
    );
    return _billSyncChain;
  }

  Future<void> _runSyncBillNotifications(List<BillInstance> instances) async {
    if (kIsWeb || !_initialized) return;
    final activeIds = <String>{};
    final now = DateTime.now();

    for (final instance in instances) {
      activeIds.add(instance.id);
      try {
        final isInactive =
            instance.status == 'PAID' || instance.deletedAt != null;
        if (isInactive) {
          final cancelSig = 'CANCELLED:${instance.status}';
          if (_syncedBillSignatures[instance.id] != cancelSig) {
            await cancelBillNotification(instance.id);
            _syncedBillSignatures[instance.id] = cancelSig;
          }
          continue;
        }

        final targetTime = instance.status == 'SNOOZED' &&
                instance.snoozedUntil != null
            ? instance.snoozedUntil!.toLocal()
            : instance.dueAt.toLocal();
        final sig =
            '${instance.status}:${instance.title}:${instance.estimatedAmount}:${targetTime.millisecondsSinceEpoch}';

        if (_syncedBillSignatures[instance.id] == sig) {
          continue;
        }

        if (instance.dueAt.toLocal().isAfter(
              now.subtract(const Duration(days: 1)),
            )) {
          await scheduleBillNotification(instance);
          _syncedBillSignatures[instance.id] = sig;
        }
      } catch (e) {
        debugPrint('syncBillNotifications error: $e');
      }
    }

    _syncedBillSignatures.removeWhere((id, _) => !activeIds.contains(id));
  }

  void _onForegroundResponse(NotificationResponse response) {
    final data = _decodePayload(response.payload ?? '');
    if (data == null) return;

    final type = data['type'] as String?;
    if (type == 'empathy') {
      if (response.actionId == NotificationIds.actionNihilToday) {
        final db = _attachedDb;
        if (db != null) {
          unawaited(db.financeDao.recordNihilSpendingToday());
          unawaited(_plugin.cancel(NotificationIds.sadReminderNotificationId));
        }
        return;
      }
      if (!_quickInputTapController.isClosed) {
        _quickInputTapController.add(null);
      }
      return;
    }

    final billInstanceId = data['billInstanceId'] as String?;
    if (billInstanceId == null || billInstanceId.isEmpty) return;

    final actionId = response.actionId;
    if (actionId == NotificationIds.actionSnooze ||
        actionId == NotificationIds.actionUnpaid) {
      final db = _attachedDb;
      if (db != null) {
        unawaited(
          handleActionStatic(
            db: db,
            actionId: actionId,
            billInstanceId: billInstanceId,
            plugin: _plugin,
          ),
        );
      }
      return;
    }

    if (!_billTapController.isClosed) {
      _billTapController.add(billInstanceId);
    }
  }

  static Future<void> handleActionStatic({
    required AppDatabase db,
    required String? actionId,
    required String billInstanceId,
    FlutterLocalNotificationsPlugin? plugin,
  }) async {
    final activePlugin = plugin ?? FlutterLocalNotificationsPlugin();
    final now = DateTime.now();

    if (actionId == NotificationIds.actionSnooze) {
      final snoozeUntil = now.add(const Duration(hours: 2));
      final updated = await db.billDao.snoozeBillInstance(
        billInstanceId: billInstanceId,
        snoozedUntil: snoozeUntil,
      );
      if (updated != null && updated.status != 'PAID') {
        await scheduleAt(
          plugin: activePlugin,
          instance: updated,
          scheduledLocal: snoozeUntil,
        );
      }
    } else if (actionId == NotificationIds.actionUnpaid) {
      final updated = await db.billDao.markBillUnpaidPending(
        billInstanceId: billInstanceId,
      );
      if (updated != null && updated.status != 'PAID') {
        final tomorrowMorning =
            DateTime(now.year, now.month, now.day + 1, 9, 0);
        await scheduleAt(
          plugin: activePlugin,
          instance: updated,
          scheduledLocal: tomorrowMorning,
          customBodyPrefix: 'Tertunda • Belum ditunaikan: ',
        );
      }
    }
  }

  static Future<void> scheduleAt({
    required FlutterLocalNotificationsPlugin plugin,
    required BillInstance instance,
    required DateTime scheduledLocal,
    String customBodyPrefix = '',
  }) async {
    _ensureSafeLocalTimezone();
    final id = BillScheduleCalculator.notificationIdFor(instance.id);
    final tzTime = tz.TZDateTime.from(scheduledLocal, tz.local);
    final amountText = MoneyFormatter.formatIdr(instance.estimatedAmount);
    final body =
        '${customBodyPrefix}Estimasi $amountText • Tap untuk Input Sekarang';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationIds.billChannelId,
        NotificationIds.billChannelName,
        importance: Importance.high,
        priority: Priority.high,
        actions: [
          AndroidNotificationAction(
            NotificationIds.actionSnooze,
            'Input Nanti',
            showsUserInterface: false,
            cancelNotification: true,
          ),
          AndroidNotificationAction(
            NotificationIds.actionUnpaid,
            'Belum Ada Pembayaran',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: NotificationIds.billCategoryId,
      ),
    );

    try {
      await plugin.zonedSchedule(
        id,
        'Tagihan: ${instance.title}',
        body,
        tzTime,
        details,
        payload: jsonEncode({
          'type': 'bill',
          'billInstanceId': instance.id,
        }),
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } on PlatformException catch (e) {
      if (e.code == 'exact_alarms_not_permitted') {
        try {
          await plugin.zonedSchedule(
            id,
            'Tagihan: ${instance.title}',
            body,
            tzTime,
            details,
            payload: jsonEncode({
              'type': 'bill',
              'billInstanceId': instance.id,
            }),
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        } catch (fallbackErr) {
          debugPrint('zonedSchedule inexact fallback failed: $fallbackErr');
        }
      } else {
        debugPrint('zonedSchedule failed: $e');
      }
    } catch (e) {
      debugPrint('zonedSchedule unexpected error: $e');
    }
  }

  static void _ensureSafeLocalTimezone() {
    try {
      tz.local;
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    }
  }

  Future<void> dispose() async {
    await _billTapController.close();
    await _quickInputTapController.close();
  }
}
