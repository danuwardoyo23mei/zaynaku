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

  Future<BillTemplate?> getBillTemplateByCategoryId(String categoryId) {
    return (select(billTemplates)
          ..where(
            (t) => t.categoryId.equals(categoryId) & t.deletedAt.isNull(),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  /// Creates or updates a monthly BillTemplate + active BillInstance linked to a
  /// SAVING_FUND or INSTALLMENT budget category so users automatically get reminders.
  Future<BillInstance?> upsertLinkedBillForCategory({
    required String householdId,
    required String categoryId,
    required String title,
    required int monthlyAmount,
    required String categoryKind, // SAVING_FUND | INSTALLMENT
    int? targetAmount,
    int dueDay = 1,
    int reminderHour = 8,
    int reminderMinute = 0,
    DateTime? now,
  }) async {
    if (monthlyAmount <= 0 && (targetAmount == null || targetAmount <= 0)) {
      return null;
    }

    final cleanTitle = title.trim();
    final estimated = monthlyAmount > 0 ? monthlyAmount : targetAmount!;
    final billKind = categoryKind == 'INSTALLMENT' ? 'INSTALLMENT' : 'REGULAR';
    final payoffTarget =
        (categoryKind == 'INSTALLMENT' && targetAmount != null && targetAmount > 0)
            ? targetAmount
            : null;
    final clampedDueDay = dueDay.clamp(1, 31);
    final utcNow = (now ?? DateTime.now()).toUtc();

    final existingTpl = await getBillTemplateByCategoryId(categoryId);
    if (existingTpl == null) {
      final created = await createBillWithInstance(
        householdId: householdId,
        title: cleanTitle,
        estimatedAmount: estimated,
        scheduleType: 'MONTHLY',
        billKind: billKind,
        totalPayoffAmount: payoffTarget,
        categoryId: categoryId,
        dueDay: clampedDueDay,
        reminderHour: reminderHour,
        reminderMinute: reminderMinute,
        now: now,
      );
      return created.instance;
    }

    final nextDueLocal = BillScheduleCalculator.computeNextDueAt(
      scheduleType: 'MONTHLY',
      dueDay: clampedDueDay,
      hour: reminderHour,
      minute: reminderMinute,
      now: now,
    );
    final nextPeriodKey = BillScheduleCalculator.periodKeyFor(
      scheduleType: 'MONTHLY',
      dueAt: nextDueLocal,
    );

    BillInstance? activeInstance;

    await transaction(() async {
      await (update(billTemplates)..where((t) => t.id.equals(existingTpl.id)))
          .write(
        BillTemplatesCompanion(
          title: Value(cleanTitle),
          estimatedAmount: Value(estimated),
          billKind: Value(billKind),
          totalPayoffAmount: Value(payoffTarget),
          dueDay: Value(clampedDueDay),
          reminderHour: Value(reminderHour),
          reminderMinute: Value(reminderMinute),
          isActive: const Value(true),
          updatedAt: Value(utcNow),
        ),
      );

      await _enqueueOutbox(
        entityType: 'bill_templates',
        entityId: existingTpl.id,
        operation: 'UPSERT',
        payload: {
          'id': existingTpl.id,
          'household_id': existingTpl.householdId,
          'category_id': categoryId,
          'title': cleanTitle,
          'estimated_amount': estimated,
          'bill_kind': billKind,
          'total_payoff_amount': payoffTarget,
          'paid_total_amount': existingTpl.paidTotalAmount,
          'schedule_type': 'MONTHLY',
          'due_day': clampedDueDay,
          'due_weekday': null,
          'due_date': null,
          'reminder_hour': reminderHour,
          'reminder_minute': reminderMinute,
          'is_active': true,
          'updated_at': utcNow.toIso8601String(),
        },
      );

      final unpaidInstances = await (select(billInstances)
            ..where(
              (b) =>
                  b.templateId.equals(existingTpl.id) &
                  b.deletedAt.isNull() &
                  b.status.isNotValue('PAID'),
            )
            ..orderBy([(b) => OrderingTerm.desc(b.dueAt)]))
          .get();

      if (unpaidInstances.isNotEmpty) {
        for (final inst in unpaidInstances) {
          final updatedDueLocal = BillScheduleCalculator.computeNextDueAt(
            scheduleType: 'MONTHLY',
            dueDay: clampedDueDay,
            hour: reminderHour,
            minute: reminderMinute,
            now: DateTime(inst.dueAt.toLocal().year, inst.dueAt.toLocal().month, 1),
          );
          final nextInst = BillInstance(
            id: inst.id,
            householdId: inst.householdId,
            templateId: inst.templateId,
            categoryId: inst.categoryId,
            title: cleanTitle,
            estimatedAmount: estimated,
            periodKey: inst.periodKey,
            dueAt: inst.status == 'UPCOMING'
                ? updatedDueLocal.toUtc()
                : inst.dueAt,
            status: inst.status,
            snoozedUntil: inst.snoozedUntil,
            paidTransactionId: inst.paidTransactionId,
            updatedBy: inst.updatedBy,
            createdAt: inst.createdAt,
            updatedAt: utcNow,
            deletedAt: inst.deletedAt,
          );
          await (update(billInstances)..where((b) => b.id.equals(inst.id)))
              .write(
            BillInstancesCompanion(
              title: Value(cleanTitle),
              estimatedAmount: Value(estimated),
              dueAt: Value(nextInst.dueAt),
              updatedAt: Value(utcNow),
            ),
          );
          await _enqueueBillInstanceOutbox(nextInst, utcNow);
          activeInstance ??= nextInst;
        }
      } else {
        final instanceId = _uuid.v4();
        final createdInst = BillInstance(
          id: instanceId,
          householdId: existingTpl.householdId,
          templateId: existingTpl.id,
          categoryId: categoryId,
          title: cleanTitle,
          estimatedAmount: estimated,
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
        await into(billInstances).insert(
          BillInstancesCompanion.insert(
            id: instanceId,
            householdId: existingTpl.householdId,
            templateId: existingTpl.id,
            categoryId: Value(categoryId),
            title: cleanTitle,
            estimatedAmount: Value(estimated),
            periodKey: nextPeriodKey,
            dueAt: nextDueLocal.toUtc(),
            status: const Value('UPCOMING'),
            createdAt: Value(utcNow),
            updatedAt: Value(utcNow),
          ),
        );
        await _enqueueBillInstanceOutbox(createdInst, utcNow);
        activeInstance = createdInst;
      }
    });

    return activeInstance;
  }

  /// Soft-deletes a bill instance (and optionally its recurring template & unpaid siblings).
  /// Returns all deleted BillInstance IDs so local notifications can be cancelled.
  Future<List<String>> deleteBill({
    required String billInstanceId,
    bool deleteSeries = true,
  }) async {
    final target = await getBillInstanceById(billInstanceId);
    if (target == null || target.deletedAt != null) return const [];

    final utcNow = DateTime.now().toUtc();
    final deletedInstanceIds = <String>[];

    await transaction(() async {
      if (deleteSeries) {
        await (update(billTemplates)
              ..where((t) => t.id.equals(target.templateId)))
            .write(
          BillTemplatesCompanion(
            isActive: const Value(false),
            deletedAt: Value(utcNow),
            updatedAt: Value(utcNow),
          ),
        );
        await _enqueueOutbox(
          entityType: 'bill_templates',
          entityId: target.templateId,
          operation: 'DELETE',
          payload: {
            'id': target.templateId,
            'is_active': false,
            'deleted_at': utcNow.toIso8601String(),
            'updated_at': utcNow.toIso8601String(),
          },
        );

        final siblings = await (select(billInstances)
              ..where(
                (b) =>
                    b.templateId.equals(target.templateId) &
                    b.deletedAt.isNull() &
                    (b.id.equals(billInstanceId) | b.status.isNotValue('PAID')),
              ))
            .get();
        for (final inst in siblings) {
          await (update(billInstances)..where((b) => b.id.equals(inst.id)))
              .write(
            BillInstancesCompanion(
              deletedAt: Value(utcNow),
              updatedAt: Value(utcNow),
            ),
          );
          await _enqueueOutbox(
            entityType: 'bill_instances',
            entityId: inst.id,
            operation: 'DELETE',
            payload: {
              'id': inst.id,
              'deleted_at': utcNow.toIso8601String(),
              'updated_at': utcNow.toIso8601String(),
            },
          );
          deletedInstanceIds.add(inst.id);
        }
      } else {
        await (update(billInstances)
              ..where((b) => b.id.equals(billInstanceId)))
            .write(
          BillInstancesCompanion(
            deletedAt: Value(utcNow),
            updatedAt: Value(utcNow),
          ),
        );
        await _enqueueOutbox(
          entityType: 'bill_instances',
          entityId: billInstanceId,
          operation: 'DELETE',
          payload: {
            'id': billInstanceId,
            'deleted_at': utcNow.toIso8601String(),
            'updated_at': utcNow.toIso8601String(),
          },
        );
        deletedInstanceIds.add(billInstanceId);
      }
    });

    return deletedInstanceIds;
  }

  /// Soft-deletes any linked BillTemplates and unpaid BillInstances for a budget category.
  /// Returns deleted instance IDs for notification cleanup.
  Future<List<String>> softDeleteLinkedBillsForCategory(
    String categoryId,
  ) async {
    final templates = await (select(billTemplates)
          ..where(
            (t) => t.categoryId.equals(categoryId) & t.deletedAt.isNull(),
          ))
        .get();
    if (templates.isEmpty) return const [];

    final utcNow = DateTime.now().toUtc();
    final deletedInstanceIds = <String>[];

    await transaction(() async {
      for (final tpl in templates) {
        await (update(billTemplates)..where((t) => t.id.equals(tpl.id))).write(
          BillTemplatesCompanion(
            isActive: const Value(false),
            deletedAt: Value(utcNow),
            updatedAt: Value(utcNow),
          ),
        );
        await _enqueueOutbox(
          entityType: 'bill_templates',
          entityId: tpl.id,
          operation: 'DELETE',
          payload: {
            'id': tpl.id,
            'is_active': false,
            'deleted_at': utcNow.toIso8601String(),
            'updated_at': utcNow.toIso8601String(),
          },
        );

        final unpaid = await (select(billInstances)
              ..where(
                (b) =>
                    b.templateId.equals(tpl.id) &
                    b.deletedAt.isNull() &
                    b.status.isNotValue('PAID'),
              ))
            .get();
        for (final inst in unpaid) {
          await (update(billInstances)..where((b) => b.id.equals(inst.id)))
              .write(
            BillInstancesCompanion(
              deletedAt: Value(utcNow),
              updatedAt: Value(utcNow),
            ),
          );
          await _enqueueOutbox(
            entityType: 'bill_instances',
            entityId: inst.id,
            operation: 'DELETE',
            payload: {
              'id': inst.id,
              'deleted_at': utcNow.toIso8601String(),
              'updated_at': utcNow.toIso8601String(),
            },
          );
          deletedInstanceIds.add(inst.id);
        }
      }
    });

    return deletedInstanceIds;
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
