import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/money_text.dart';
import '../transactions/quick_input_sheet.dart';

class BillsScreen extends ConsumerWidget {
  const BillsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final instancesAsync = ref.watch(billInstancesProvider);
    final templates = ref.watch(billTemplatesProvider).valueOrNull ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tagihan & Pengingat', style: textTheme.titleLarge),
            Text(
              '${templates.length} jadwal aktif (1x, mingguan, bulanan)',
              style: textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_active_outlined),
            tooltip: 'Aktifkan Izin Notifikasi',
            onPressed: () async {
              await ref.read(notificationServiceProvider).requestPermissions();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Izin notifikasi & alarm tagihan diperiksa.'),
                  ),
                );
              }
            },
          ),
          if (householdId != null)
            IconButton(
              icon: const Icon(Icons.add_circle_outline_rounded),
              tooltip: 'Tambah Tagihan',
              onPressed: () => _showCreateBillSheet(context, ref, householdId),
            ),
        ],
      ),
      body: instancesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat tagihan: $e')),
        data: (instances) {
          if (instances.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: AppColors.primarySage,
                          size: 32,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Belum Ada Tagihan Terjadwal',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Tambahkan tagihan sekali aktif, mingguan, atau bulanan. Notifikasi dilengkapi tombol Input Nanti, Belum Ada Pembayaran, dan Input Sekarang.',
                          style: textTheme.bodySmall,
                        ),
                        if (householdId != null) ...[
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: () =>
                                _showCreateBillSheet(context, ref, householdId),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Buat Tagihan Pertama'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          final now = DateTime.now();
          final unpaid = instances
              .where(
                (b) =>
                    b.status != 'PAID' &&
                    (b.status == 'UNPAID_PENDING' ||
                        b.dueAt.toLocal().isBefore(now)),
              )
              .toList();
          final upcoming = instances
              .where((b) => b.status != 'PAID' && !unpaid.contains(b))
              .toList();
          final paid = instances.where((b) => b.status == 'PAID').toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (unpaid.isNotEmpty) ...[
                _SectionHeader(
                  title: 'Belum Ditunaikan (${unpaid.length})',
                  color: AppColors.overTerracotta,
                ),
                const SizedBox(height: 8),
                for (final bill in unpaid) ...[
                  _BillCard(bill: bill, isOverdueOrPending: true),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),
              ],
              if (upcoming.isNotEmpty) ...[
                _SectionHeader(
                  title: 'Terjadwal (${upcoming.length})',
                  color: AppColors.primarySage,
                ),
                const SizedBox(height: 8),
                for (final bill in upcoming) ...[
                  _BillCard(bill: bill, isOverdueOrPending: false),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),
              ],
              if (paid.isNotEmpty) ...[
                _SectionHeader(
                  title: 'Sudah Lunas (${paid.length})',
                  color: AppColors.safeGreen,
                ),
                const SizedBox(height: 8),
                for (final bill in paid) ...[
                  _BillCard(bill: bill, isOverdueOrPending: false),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _showCreateBillSheet(
    BuildContext context,
    WidgetRef ref,
    String householdId,
  ) async {
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    final categories =
        ref.read(categorySpendingProvider).valueOrNull ?? const [];

    var scheduleType = 'MONTHLY';
    var selectedDay = DateTime.now().day;
    var selectedWeekday = DateTime.now().weekday;
    var selectedOnceDate = DateTime.now().add(const Duration(days: 1));
    var reminderTime = const TimeOfDay(hour: 8, minute: 0);
    String? selectedCategoryId =
        categories.isNotEmpty ? categories.first.category.id : null;

    const weekdayNames = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Buat Tagihan Baru',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Nama Tagihan (mis. Listrik PLN / SPP Anak)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Nominal Estimasi (Rp)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ONCE', label: Text('Sekali')),
                    ButtonSegment(value: 'WEEKLY', label: Text('Mingguan')),
                    ButtonSegment(value: 'MONTHLY', label: Text('Bulanan')),
                  ],
                  selected: {scheduleType},
                  onSelectionChanged: (s) =>
                      setModalState(() => scheduleType = s.first),
                ),
                const SizedBox(height: 12),
                if (scheduleType == 'ONCE')
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tanggal Jatuh Tempo'),
                    trailing: Text(
                      DateFormat('dd MMM yyyy', 'id_ID')
                          .format(selectedOnceDate),
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: selectedOnceDate,
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 730)),
                      );
                      if (picked != null) {
                        setModalState(() => selectedOnceDate = picked);
                      }
                    },
                  )
                else if (scheduleType == 'WEEKLY')
                  DropdownButtonFormField<int>(
                    initialValue: selectedWeekday,
                    decoration: const InputDecoration(
                      labelText: 'Hari Pengingat Mingguan',
                      border: OutlineInputBorder(),
                    ),
                    items: List.generate(
                      7,
                      (i) => DropdownMenuItem(
                        value: i + 1,
                        child: Text(weekdayNames[i]),
                      ),
                    ),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedWeekday = v);
                    },
                  )
                else
                  DropdownButtonFormField<int>(
                    initialValue: selectedDay,
                    decoration: const InputDecoration(
                      labelText: 'Tanggal Jatuh Tempo Bulanan (1–31)',
                      border: OutlineInputBorder(),
                    ),
                    items: List.generate(
                      31,
                      (i) => DropdownMenuItem(
                        value: i + 1,
                        child: Text('Tanggal ${i + 1}'),
                      ),
                    ),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedDay = v);
                    },
                  ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Jam Notifikasi'),
                  trailing: Text(reminderTime.format(ctx)),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: reminderTime,
                    );
                    if (picked != null) {
                      setModalState(() => reminderTime = picked);
                    }
                  },
                ),
                if (categories.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategoryId,
                    decoration: const InputDecoration(
                      labelText: 'Kategori Anggaran',
                      border: OutlineInputBorder(),
                    ),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.category.id,
                            child: Text(
                              'P${c.category.priority} • ${c.category.name}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setModalState(() => selectedCategoryId = v),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final title = titleController.text.trim();
                    final amount = int.tryParse(
                          amountController.text.replaceAll(
                            RegExp(r'[^0-9]'),
                            '',
                          ),
                        ) ??
                        0;
                    if (title.isEmpty || amount <= 0) return;

                    final created = await ref
                        .read(appDatabaseProvider)
                        .billDao
                        .createBillWithInstance(
                          householdId: householdId,
                          title: title,
                          estimatedAmount: amount,
                          scheduleType: scheduleType,
                          categoryId: selectedCategoryId,
                          dueDay: scheduleType == 'MONTHLY' ? selectedDay : null,
                          dueWeekday:
                              scheduleType == 'WEEKLY' ? selectedWeekday : null,
                          dueDate:
                              scheduleType == 'ONCE' ? selectedOnceDate : null,
                          reminderHour: reminderTime.hour,
                          reminderMinute: reminderTime.minute,
                        );

                    await ref
                        .read(notificationServiceProvider)
                        .scheduleBillNotification(created.instance);
                    unawaited(ref.read(syncServiceProvider).flushOutbox());
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Simpan & Jadwalkan Notifikasi'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.color});

  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color),
    );
  }
}

class _BillCard extends ConsumerWidget {
  const _BillCard({
    required this.bill,
    required this.isOverdueOrPending,
  });

  final BillInstance bill;
  final bool isOverdueOrPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final dueLocal = bill.dueAt.toLocal();
    final isPaid = bill.status == 'PAID';

    final (String statusLabel, Color statusColor) = switch (bill.status) {
      'PAID' => ('Lunas', AppColors.safeGreen),
      'UNPAID_PENDING' => ('Belum Ada Pembayaran', AppColors.overTerracotta),
      'SNOOZED' => ('Ditunda (Input Nanti)', AppColors.warningAmber),
      _ => (
          isOverdueOrPending ? 'Lewat Jatuh Tempo' : 'Terjadwal',
          isOverdueOrPending ? AppColors.overTerracotta : AppColors.priority2,
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bill.title, style: textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        'Jatuh tempo: ${DateFormat('dd MMM yyyy • HH:mm', 'id_ID').format(dueLocal)}',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                MoneyText(
                  amount: bill.estimatedAmount,
                  color: isPaid ? AppColors.safeGreen : statusColor,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                statusLabel,
                style: textTheme.bodySmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (!isPaid) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonal(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        shape: const RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.vertical(top: Radius.circular(24)),
                        ),
                        builder: (_) => QuickInputSheet(
                          billInstanceId: bill.id,
                          initialAmount: bill.estimatedAmount,
                          initialCategoryId: bill.categoryId,
                          initialNote: bill.title,
                        ),
                      );
                    },
                    child: const Text('Input Sekarang'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final db = ref.read(appDatabaseProvider);
                      final until = DateTime.now().add(const Duration(hours: 2));
                      final updated = await db.billDao.snoozeBillInstance(
                        billInstanceId: bill.id,
                        snoozedUntil: until,
                      );
                      if (updated != null) {
                        await ref
                            .read(notificationServiceProvider)
                            .scheduleBillNotification(updated);
                      }
                      unawaited(ref.read(syncServiceProvider).flushOutbox());
                    },
                    child: const Text('Input Nanti'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(appDatabaseProvider)
                          .billDao
                          .markBillUnpaidPending(billInstanceId: bill.id);
                      unawaited(ref.read(syncServiceProvider).flushOutbox());
                    },
                    child: const Text('Belum Ada Pembayaran'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
