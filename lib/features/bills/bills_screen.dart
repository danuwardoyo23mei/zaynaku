import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/daos/bill_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/searchable_dropdown_field.dart';
import '../transactions/quick_input_sheet.dart';

class BillsScreen extends ConsumerWidget {
  const BillsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final billsAsync = ref.watch(billsWithTemplatesProvider);
    final templates = ref.watch(billTemplatesProvider).valueOrNull ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tagihan & Cicilan', style: textTheme.titleLarge),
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
              tooltip: 'Tambah Tagihan / Cicilan',
              onPressed: () => _showCreateBillSheet(context, ref, householdId),
            ),
        ],
      ),
      body: billsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat tagihan: $e')),
        data: (items) {
          if (items.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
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
                          'Tambahkan tagihan rutin atau cicilan dengan target Nominal Lunas. Notifikasi dilengkapi tombol Input Nanti, Belum Ada Pembayaran, dan Input Sekarang.',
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
          final unpaid = items
              .where(
                (b) =>
                    b.instance.status != 'PAID' &&
                    (b.instance.status == 'UNPAID_PENDING' ||
                        b.instance.dueAt.toLocal().isBefore(now)),
              )
              .toList();
          final upcoming = items
              .where((b) => b.instance.status != 'PAID' && !unpaid.contains(b))
              .toList();
          final paid =
              items.where((b) => b.instance.status == 'PAID').toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
            children: [
              if (unpaid.isNotEmpty) ...[
                _SectionHeader(
                  title: 'Belum Ditunaikan (${unpaid.length})',
                  color: AppColors.overTerracotta,
                ),
                const SizedBox(height: 8),
                for (final item in unpaid) ...[
                  _BillCard(item: item, isOverdueOrPending: true),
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
                for (final item in upcoming) ...[
                  _BillCard(item: item, isOverdueOrPending: false),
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
                for (final item in paid) ...[
                  _BillCard(item: item, isOverdueOrPending: false),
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
    final totalPayoffController = TextEditingController();
    final initialPaidController = TextEditingController(text: '0');
    final categories =
        ref.read(categorySpendingProvider).valueOrNull ?? const [];

    var billKind = 'REGULAR'; // REGULAR | INSTALLMENT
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                  'Buat Tagihan / Cicilan Baru',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'REGULAR',
                      icon: Icon(Icons.receipt_long_outlined, size: 17),
                      label: Text('Tagihan Rutin'),
                    ),
                    ButtonSegment(
                      value: 'INSTALLMENT',
                      icon: Icon(Icons.credit_score_outlined, size: 17),
                      label: Text('Cicilan (Target Lunas)'),
                    ),
                  ],
                  selected: {billKind},
                  onSelectionChanged: (s) =>
                      setModalState(() => billKind = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: InputDecoration(
                    labelText: billKind == 'INSTALLMENT'
                        ? 'Nama Cicilan (mis. Cicilan Motor / KPR)'
                        : 'Nama Tagihan (mis. Listrik PLN / SPP Anak)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: InputDecoration(
                    labelText: billKind == 'INSTALLMENT'
                        ? 'Nominal Angsuran Per Periode (Rp)'
                        : 'Nominal Estimasi (Rp)',
                  ),
                ),
                if (billKind == 'INSTALLMENT') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: totalPayoffController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Nominal Lunas / Total Kewajiban (Rp)',
                      helperText:
                          'Total target pelunasan cicilan hingga dinyatakan Lunas Penuh',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: initialPaidController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Sudah Dibayar Sebelumnya (Rp)',
                    ),
                  ),
                ],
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
                  SearchableDropdownField<String>(
                    label: 'Kategori Anggaran',
                    prefixIcon: Icons.category_outlined,
                    selectedValue: selectedCategoryId,
                    options: categories
                        .map(
                          (c) => SearchableDropdownOption<String>(
                            value: c.category.id,
                            label: 'P${c.category.priority} • ${c.category.name}',
                            searchTerms: c.category.name,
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
                    final amount = MoneyFormatter.parseIdr(amountController.text);
                    if (title.isEmpty || amount <= 0) return;

                    int? payoffAmount;
                    var initialPaid = 0;
                    if (billKind == 'INSTALLMENT') {
                      final parsedPayoff = MoneyFormatter.parseIdr(
                        totalPayoffController.text,
                      );
                      payoffAmount = parsedPayoff > 0 ? parsedPayoff : amount;
                      initialPaid = MoneyFormatter.parseIdr(
                        initialPaidController.text,
                      );
                    }

                    final created = await ref
                        .read(appDatabaseProvider)
                        .billDao
                        .createBillWithInstance(
                          householdId: householdId,
                          title: title,
                          estimatedAmount: amount,
                          billKind: billKind,
                          totalPayoffAmount: payoffAmount,
                          initialPaidAmount: initialPaid,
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
    required this.item,
    required this.isOverdueOrPending,
  });

  final BillInstanceWithTemplate item;
  final bool isOverdueOrPending;

  Future<void> _confirmDeleteBill(
    BuildContext context,
    WidgetRef ref,
    String billInstanceId,
    String title,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Tagihan?'),
        content: Text(
          'Tagihan "$title" dan jadwal pengingat berulangnya akan dihapus. '
          'Riwayat transaksi pembayaran lama tetap tersimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.overTerracotta,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final deletedIds = await ref
        .read(appDatabaseProvider)
        .billDao
        .deleteBill(billInstanceId: billInstanceId);
    final notif = ref.read(notificationServiceProvider);
    for (final id in deletedIds) {
      await notif.cancelBillNotification(id);
    }
    unawaited(ref.read(syncServiceProvider).flushOutbox());

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tagihan "$title" dihapus.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bill = item.instance;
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

    final payoffTarget = item.totalPayoffAmount;
    final hasPayoffTarget =
        item.isInstallment && payoffTarget != null && payoffTarget > 0;
    final payoffProgress = hasPayoffTarget
        ? (item.paidTotalAmount / payoffTarget).clamp(0.0, 1.0)
        : 0.0;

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
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              bill.title,
                              style: textTheme.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.isInstallment) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.sunnyGoldSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                item.isFullyPaidOff ? 'Cicilan Lunas' : 'Cicilan',
                                style: textTheme.labelSmall?.copyWith(
                                  color: item.isFullyPaidOff
                                      ? AppColors.safeGreen
                                      : AppColors.warningAmber,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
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
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  color: AppColors.overTerracotta,
                  tooltip: 'Hapus Tagihan',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _confirmDeleteBill(context, ref, bill.id, bill.title),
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
            if (hasPayoffTarget) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.lightSurfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Nominal Lunas:', style: textTheme.bodySmall),
                        MoneyText(
                          amount: payoffTarget,
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Terbayar / Sisa:', style: textTheme.bodySmall),
                        Text(
                          '${MoneyFormatter.formatIdr(item.paidTotalAmount)} / Sisa ${MoneyFormatter.formatIdr(item.remainingToPayoff)}',
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: item.isFullyPaidOff
                                ? AppColors.safeGreen
                                : AppColors.primarySage,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: payoffProgress,
                        minHeight: 7,
                        backgroundColor: AppColors.lightBorder,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          item.isFullyPaidOff
                              ? AppColors.safeGreen
                              : AppColors.sunnyGold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
                  if (hasPayoffTarget && item.remainingToPayoff > 0)
                    FilledButton(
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
                            initialAmount: item.remainingToPayoff,
                            initialCategoryId: bill.categoryId,
                            initialNote: 'Pelunasan ${bill.title}',
                          ),
                        );
                      },
                      child: const Text('Bayar Lunas'),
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
