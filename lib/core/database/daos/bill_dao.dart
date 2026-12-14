import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../features/bills/domain/bill_schedule_calculator.dart';
import '../app_database.dart';

part 'bill_dao.g.dart';

class BillInstanceWithTemplate {
  const BillInstanceWithTemplate({
    required this.instance,
    this.template,
  });

  final BillInstance instance;
  final BillTemplate? template;

  bool get isInstallment => template?.billKind == 'INSTALLMENT';
  int? get totalPayoffAmount => template?.totalPayoffAmount;
  int get paidTotalAmount => template?.paidTotalAmount ?? 0;

  int get remainingToPayoff {
    final target = totalPayoffAmount;
    if (target == null || target <= 0) return 0;
    final diff = target - paidTotalAmount;
    return diff > 0 ? diff : 0;
  }

  bool get isFullyPaidOff =>
      isInstallment &&
      totalPayoffAmount != null &&
      totalPayoffAmount! > 0 &&
      paidTotalAmount >= totalPayoffAmount!;
}

@DriftAccessor(
  tables: [
    BillTemplates,
    BillInstances,
    BudgetCategories,
    Transactions,
    SyncOutbox,
  ],
)
class BillDao extends DatabaseAccessor<AppDatabase> with _$BillDaoMixin {
  BillDao(super.db);

  static const _uuid = Uuid();

  Stream<List<BillTemplate>> watchBillTemplates(String householdId) {
    return (select(billTemplates)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.isActive.equals(true) &
                t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.title)]))
        .watch();
  }

  Stream<List<BillInstance>> watchBillInstances(String householdId) {
    return (select(billInstances)
          ..where(
            (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]))
        .watch();
  }

  Stream<List<BillInstanceWithTemplate>> watchBillsWithTemplates(
    String householdId,
  ) {
    final query = (select(billInstances)
          ..where(
            (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]))
        .join([
      leftOuterJoin(
        billTemplates,
        billTemplates.id.equalsExp(billInstances.templateId),
      ),
    ]);

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => BillInstanceWithTemplate(
                  instance: row.readTable(billInstances),
                  template: row.readTableOrNull(billTemplates),
                ),
              )
              .toList(),
        );
  }

  /// Returns bills marked `UNPAID_PENDING` or past-due and not yet `PAID`.
  Stream<List<BillInstance>> watchUnpaidOrOverdueBills({
    required String householdId,
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now()).toUtc();
    return (select(billInstances)
          ..where(
            (t) =>
                t.householdId.equals(householdId) &
                t.deletedAt.isNull() &
                t.status.isNotValue('PAID') &
                (t.status.equals('UNPAID_PENDING') |
                    t.dueAt.isSmallerThanValue(cutoff)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]))
        .watch();
  }

  Future<BillInstance?> getBillInstanceById(String id) {
    return (select(billInstances)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<BillTemplate?> getBillTemplateById(String id) {
    return (select(billTemplates)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  /// Creates a bill template and ensures its initial/current BillInstance exists.
  Future<({String templateId, BillInstance instance})> createBillWithInstance({
    required String householdId,
    required String title,
    required int estimatedAmount,
    required String scheduleType, // ONCE | WEEKLY | MONTHLY
    String billKind = 'REGULAR', // REGULAR | INSTALLMENT
    int? totalPayoffAmount,
    int initialPaidAmount = 0,
    String? categoryId,
    int? dueDay,
    int? dueWeekday,
    DateTime? dueDate,
    int reminderHour = 8,
    int reminderMinute = 0,
    DateTime? now,
  }) async {
    final templateId = _uuid.v4();
    final instanceId = _uuid.v4();
    final utcNow = (now ?? DateTime.now()).toUtc();

    final nextDueLocal = BillScheduleCalculator.computeNextDueAt(
      scheduleType: scheduleType,
      onceDate: dueDate,
      dueWeekday: dueWeekday,
      dueDay: dueDay,
      hour: reminderHour,
      minute: reminderMinute,
      now: now,
    );
    final periodKey = BillScheduleCalculator.periodKeyFor(
      scheduleType: scheduleType,
      dueAt: nextDueLocal,
    );

    late BillInstance createdInstance;

    await transaction(() async {
      await into(billTemplates).insert(
        BillTemplatesCompanion.insert(
          id: templateId,
          householdId: householdId,
          categoryId: Value(categoryId),
          title: title.trim(),
          estimatedAmount: Value(estimatedAmount),
          billKind: Value(billKind),
          totalPayoffAmount: Value(totalPayoffAmount),
          paidTotalAmount: Value(initialPaidAmount),
          scheduleType: scheduleType,
          dueDay: Value(dueDay),
          dueWeekday: Value(dueWeekday),
          dueDate: Value(dueDate?.toUtc()),
          reminderHour: Value(reminderHour),
          reminderMinute: Value(reminderMinute),
          isActive: const Value(true),
          createdAt: Value(utcNow),
          updatedAt: Value(utcNow),
        ),
      );

      createdInstance = BillInstance(
        id: instanceId,
        householdId: householdId,
        templateId: templateId,
        categoryId: categoryId,
        title: title.trim(),
        estimatedAmount: estimatedAmount,
        periodKey: periodKey,
        dueAt: nextDueLocal.toUtc(),
        status: 'UPCOMING',
        snoozedUntil: null,
        paidTransactionId: null,
        updatedBy: null,
        createdAt: utcNow,
        updatedAt: utcNow,
        deletedAt: null,
      );

      await into(billInstances).insert(
        BillInstancesCompanion.insert(
          id: instanceId,
          householdId: householdId,
          templateId: templateId,
          categoryId: Value(categoryId),
          title: title.trim(),
          estimatedAmount: Value(estimatedAmount),
          periodKey: periodKey,
          dueAt: nextDueLocal.toUtc(),
          status: const Value('UPCOMING'),
          createdAt: Value(utcNow),
          updatedAt: Value(utcNow),
        ),
      );

      await _enqueueOutbox(
        entityType: 'bill_templates',
        entityId: templateId,
        operation: 'UPSERT',
        payload: {
          'id': templateId,
          'household_id': householdId,
          'category_id': categoryId,
          'title': title.trim(),
          'estimated_amount': estimatedAmount,
          'bill_kind': billKind,
          'total_payoff_amount': totalPayoffAmount,
          'paid_total_amount': initialPaidAmount,
          'schedule_type': scheduleType,
          'due_day': dueDay,
          'due_weekday': dueWeekday,
          'due_date': dueDate?.toIso8601String(),
          'reminder_hour': reminderHour,
          'reminder_minute': reminderMinute,
          'is_active': true,
          'updated_at': utcNow.toIso8601String(),
        },
      );

      await _enqueueBillInstanceOutbox(createdInstance, utcNow);
    });

    return (templateId: templateId, instance: createdInstance);
  }

  /// Called by "Input Nanti" notification action or UI snooze button.
  Future<BillInstance?> snoozeBillInstance({
    required String billInstanceId,
    required DateTime snoozedUntil,
  }) async {
    final existing = await getBillInstanceById(billInstanceId);
    if (existing == null || existing.status == 'PAID') return existing;

    final utcNow = DateTime.now().toUtc();
    final updated = BillInstance(
      id: existing.id,
      householdId: existing.householdId,
      templateId: existing.templateId,
      categoryId: existing.categoryId,
      title: existing.title,
      estimatedAmount: existing.estimatedAmount,
      periodKey: existing.periodKey,
      dueAt: existing.dueAt,
      status: 'SNOOZED',
      snoozedUntil: snoozedUntil.toUtc(),
      paidTransactionId: existing.paidTransactionId,
      updatedBy: existing.updatedBy,
      createdAt: existing.createdAt,
      updatedAt: utcNow,
      deletedAt: existing.deletedAt,
    );

    await transaction(() async {
      await (update(billInstances)..where((t) => t.id.equals(billInstanceId)))
          .write(
        BillInstancesCompanion(
          status: const Value('SNOOZED'),
          snoozedUntil: Value(snoozedUntil.toUtc()),
          updatedAt: Value(utcNow),
        ),
      );
      await _enqueueBillInstanceOutbox(updated, utcNow);
    });

    return updated;
  }

  /// Called by "Belum Ada Pembayaran" notification action or UI button.
  Future<BillInstance?> markBillUnpaidPending({
    required String billInstanceId,
  }) async {
    final existing = await getBillInstanceById(billInstanceId);
    if (existing == null || existing.status == 'PAID') return existing;

    final utcNow = DateTime.now().toUtc();
    final updated = BillInstance(
      id: existing.id,
      householdId: existing.householdId,
      templateId: existing.templateId,
      categoryId: existing.categoryId,
      title: existing.title,
      estimatedAmount: existing.estimatedAmount,
      periodKey: existing.periodKey,
      dueAt: existing.dueAt,
      status: 'UNPAID_PENDING',
      snoozedUntil: null,
      paidTransactionId: existing.paidTransactionId,
      updatedBy: existing.updatedBy,
      createdAt: existing.createdAt,
      updatedAt: utcNow,
      deletedAt: existing.deletedAt,
    );

    await transaction(() async {
      await (update(billInstances)..where((t) => t.id.equals(billInstanceId)))
          .write(
        BillInstancesCompanion(
          status: const Value('UNPAID_PENDING'),
          snoozedUntil: const Value(null),
          updatedAt: Value(utcNow),
        ),
      );
      await _enqueueBillInstanceOutbox(updated, utcNow);
    });

    return updated;
  }

  /// Generates the next recurring BillInstance when a WEEKLY/MONTHLY bill is paid,
  /// unless it is an INSTALLMENT that has already reached its total payoff (Nominal Lunas).
  Future<BillInstance?> ensureNextRecurringInstance(String paidInstanceId) async {
    final paid = await getBillInstanceById(paidInstanceId);
    if (paid == null) return null;

    final template = await getBillTemplateById(paid.templateId);
    if (template == null ||
        !template.isActive ||
        template.scheduleType == 'ONCE') {
      return null;
    }

    if (template.billKind == 'INSTALLMENT' &&
        template.totalPayoffAmount != null &&
        template.totalPayoffAmount! > 0 &&
        template.paidTotalAmount >= template.totalPayoffAmount!) {
      return null;
    }

    final nextDueLocal = BillScheduleCalculator.computeFollowingDueAt(
      scheduleType: template.scheduleType,
      currentDueAt: paid.dueAt.toLocal(),
      dueDay: template.dueDay,
      hour: template.reminderHour,
      minute: template.reminderMinute,
    );
    final nextPeriodKey = BillScheduleCalculator.periodKeyFor(
      scheduleType: template.scheduleType,
      dueAt: nextDueLocal,
    );

    final alreadyExists = await (select(billInstances)
          ..where(
            (t) =>
                t.templateId.equals(template.id) &
                t.periodKey.equals(nextPeriodKey) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (alreadyExists != null) return alreadyExists;

    final nextId = _uuid.v4();
    final utcNow = DateTime.now().toUtc();
    final nextInstance = BillInstance(
      id: nextId,
      householdId: template.householdId,
      templateId: template.id,
      categoryId: template.categoryId,
      title: template.title,
      estimatedAmount: template.estimatedAmount,
      periodKey: nextPeriodKey,
      dueAt: nextDueLocal.toUtc(),
      status: 'UPCOMING',
      snoozedUntil: null,
      paidTransactionId: null,
      updatedBy: null,
      createdAt: utcNow,
      updatedAt: utcNow,
      deletedAt: null,
    );

    await transaction(() async {
      await into(billInstances).insert(
        BillInstancesCompanion.insert(
          id: nextId,
          householdId: template.householdId,
          templateId: template.id,
          categoryId: Value(template.categoryId),
          title: template.title,
          estimatedAmount: Value(template.estimatedAmount),
          periodKey: nextPeriodKey,
          dueAt: nextDueLocal.toUtc(),
          status: const Value('UPCOMING'),
          createdAt: Value(utcNow),
          updatedAt: Value(utcNow),
        ),
      );
      await _enqueueBillInstanceOutbox(nextInstance, utcNow);
    });

    return nextInstance;
  }

  Future<void> _enqueueBillInstanceOutbox(
    BillInstance instance,
    DateTime utcNow,
  ) async {
    await _enqueueOutbox(
      entityType: 'bill_instances',
      entityId: instance.id,
      operation: 'UPSERT',
      payload: {
        'id': instance.id,
        'household_id': instance.householdId,
        'template_id': instance.templateId,
        'category_id': instance.categoryId,
        'title': instance.title,
        'estimated_amount': instance.estimatedAmount,
        'period_key': instance.periodKey,
        'due_at': instance.dueAt.toIso8601String(),
        'status': instance.status,
        'snoozed_until': instance.snoozedUntil?.toIso8601String(),
        'paid_transaction_id': instance.paidTransactionId,
        'updated_at': utcNow.toIso8601String(),
      },
    );
  }

  Future<void> _enqueueOutbox({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
  }) async {
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        mutationId: _uuid.v4(),
        entityType: entityType,
        entityId: entityId,
        operation: operation,
        payloadJson: jsonEncode(payload),
      ),
    );
  }
}
