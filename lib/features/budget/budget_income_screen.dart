import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/database/daos/finance_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/period_helper.dart';
import '../../core/widgets/budget_progress_bar.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import 'domain/waterfall_calculator.dart';

class BudgetIncomeScreen extends ConsumerStatefulWidget {
  const BudgetIncomeScreen({super.key});

  @override
  ConsumerState<BudgetIncomeScreen> createState() => _BudgetIncomeScreenState();
}

class _BudgetIncomeScreenState extends ConsumerState<BudgetIncomeScreen> {
  int _sectionIndex = 0; // 0 = Anggaran Prioritas, 1 = Sumber Pemasukan

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final periodMonth = ref.watch(currentPeriodMonthProvider);
    final summary = ref.watch(waterfallSummaryProvider);
    final incomesAsync = ref.watch(incomeEntriesProvider);
    final categoriesAsync = ref.watch(categorySpendingProvider);
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Anggaran & Pemasukan', style: textTheme.titleLarge),
            Text(
              PeriodHelper.formatPeriodLabel(periodMonth),
              style: textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          if (householdId != null)
            IconButton(
              icon: const Icon(Icons.add_circle_outline_rounded),
              tooltip: _sectionIndex == 0 ? 'Tambah Pos Budget' : 'Tambah Pemasukan',
              onPressed: () {
                if (_sectionIndex == 0) {
                  _showBudgetCategorySheet(context, householdId);
                } else {
                  _showAddIncomeSheet(context, householdId, periodMonth);
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.layers_outlined, size: 18),
                label: Text('Budget Prioritas'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.payments_outlined, size: 18),
                label: Text('Pemasukan'),
              ),
            ],
            selected: {_sectionIndex},
            onSelectionChanged: (s) => setState(() => _sectionIndex = s.first),
          ),
          const SizedBox(height: 14),
          _WaterfallSafetyBanner(summary: summary),
          const SizedBox(height: 16),
          if (_sectionIndex == 0) ...[
            categoriesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text('Gagal memuat kategori: $e'),
              data: (items) => _PriorityBudgetList(
                items: items,
                onEditCategory: householdId == null
                    ? null
                    : (cat) => _showBudgetCategorySheet(
                          context,
                          householdId,
                          existing: cat,
                        ),
              ),
            ),
          ] else ...[
            if (householdId != null)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: () =>
                      _showAddIncomeSheet(context, householdId, periodMonth),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Tambah Pemasukan'),
                ),
              ),
            const SizedBox(height: 10),
            incomesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text('Gagal memuat pemasukan: $e'),
              data: (entries) => _IncomeEntryList(
                entries: entries,
                onMarkReceived: (entry) => _showConfirmReceivedDialog(context, entry),
                onDelete: (entry) async {
                  await ref.read(appDatabaseProvider).financeDao.deleteIncomeEntry(entry.id);
                  await ref.read(syncServiceProvider).flushOutbox();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showAddIncomeSheet(
    BuildContext context,
    String householdId,
    String periodMonth,
  ) async {
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    var incomeType = 'FIXED';
    var isReceived = true;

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Tambah Pemasukan', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'FIXED', label: Text('Pasti (Gaji)')),
                  ButtonSegment(
                    value: 'VARIABLE',
                    label: Text('Tambahan (Freelance)'),
                  ),
                ],
                selected: {incomeType},
                onSelectionChanged: (s) {
                  setModalState(() {
                    incomeType = s.first;
                    isReceived = incomeType == 'FIXED';
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleController,
                decoration: InputDecoration(
                  labelText: incomeType == 'FIXED'
                      ? 'Sumber Pemasukan (mis. Gaji Bulanan)'
                      : 'Sumber Tambahan (mis. Proyek Desain)',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nominal (Rp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Uang sudah diterima di rekening/kas'),
                subtitle: Text(
                  isReceived
                      ? 'Langsung menambah Saldo Aman bulan ini'
                      : 'Disimpan sebagai Estimasi (belum dihitung saldo aman)',
                ),
                value: isReceived,
                onChanged: (v) => setModalState(() => isReceived = v),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  final amount = int.tryParse(
                        amountController.text.replaceAll(RegExp(r'[^0-9]'), ''),
                      ) ??
                      0;
                  final title = titleController.text.trim();
                  if (title.isEmpty || amount <= 0) return;

                  await ref.read(appDatabaseProvider).financeDao.addIncomeEntry(
                        householdId: householdId,
                        title: title,
                        incomeType: incomeType,
                        periodMonth: periodMonth,
                        amount: amount,
                        isReceived: isReceived,
                      );
                  await ref.read(syncServiceProvider).flushOutbox();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Simpan Pemasukan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showConfirmReceivedDialog(
    BuildContext context,
    IncomeEntry entry,
  ) async {
    final amountController = TextEditingController(text: '${entry.amount}');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Dana Diterima'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tandai "${entry.title}" sudah masuk?'),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Nominal Riil Diterima (Rp)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () async {
              final actual = int.tryParse(
                    amountController.text.replaceAll(RegExp(r'[^0-9]'), ''),
                  ) ??
                  entry.amount;
              await ref.read(appDatabaseProvider).financeDao.markIncomeReceived(
                    entryId: entry.id,
                    actualAmount: actual,
                  );
              await ref.read(syncServiceProvider).flushOutbox();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Sudah Masuk'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBudgetCategorySheet(
    BuildContext context,
    String householdId, {
    BudgetCategory? existing,
  }) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final limitController = TextEditingController(
      text: existing != null ? '${existing.monthlyLimit}' : '',
    );
    var priority = existing?.priority ?? 1;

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                existing == null ? 'Tambah Pos Anggaran' : 'Edit Pos Anggaran',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Nama Kebutuhan (mis. Beras & Dapur)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: limitController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Batas Anggaran Bulanan (Rp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('P1 Wajib')),
                  ButtonSegment(value: 2, label: Text('P2 Penting')),
                  ButtonSegment(value: 3, label: Text('P3 Fleksibel')),
                ],
                selected: {priority},
                onSelectionChanged: (s) => setModalState(() => priority = s.first),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  final name = nameController.text.trim();
                  final limit = int.tryParse(
                        limitController.text.replaceAll(RegExp(r'[^0-9]'), ''),
                      ) ??
                      0;
                  if (name.isEmpty) return;

                  await ref.read(appDatabaseProvider).financeDao.upsertBudgetCategory(
                        id: existing?.id,
                        householdId: householdId,
                        name: name,
                        priority: priority,
                        monthlyLimit: limit,
                      );
                  await ref.read(syncServiceProvider).flushOutbox();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Simpan Pos Anggaran'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaterfallSafetyBanner extends StatelessWidget {
  const _WaterfallSafetyBanner({required this.summary});

  final WaterfallSummary summary;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String message) =
        switch (summary.safetyStatus) {
      WaterfallSafetyStatus.p1Deficit => (
          AppColors.overTerracotta,
          Icons.warning_amber_rounded,
          'Total Budget Prioritas 1 melebihi Pemasukan Pasti. Kurangi pos non-esensial atau tambahkan gaji pasti.',
        ),
      WaterfallSafetyStatus.tight => (
          AppColors.warningAmber,
          Icons.info_outline_rounded,
          'Pemasukan Pasti terserap >85% untuk Prioritas 1. Jaga pengeluaran sekunder tetap hemat.',
        ),
      WaterfallSafetyStatus.safe => (
          AppColors.safeGreen,
          Icons.verified_outlined,
          'Alokasi Aman: Kebutuhan Prioritas 1 terlindungi oleh Pemasukan Pasti.',
        ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Pemasukan Pasti', style: Theme.of(context).textTheme.bodySmall),
              MoneyText(amount: summary.totalFixedPlanned, color: color),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Budget P1 (Wajib)', style: Theme.of(context).textTheme.bodySmall),
              MoneyText(amount: summary.p1.budgetLimit),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriorityBudgetList extends StatelessWidget {
  const _PriorityBudgetList({
    required this.items,
    required this.onEditCategory,
  });

  final List<CategorySpendingView> items;
  final ValueChanged<BudgetCategory>? onEditCategory;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Belum ada pos anggaran.'),
        ),
      );
    }

    return Column(
      children: [
        for (final level in [1, 2, 3]) ...[
          _buildTierSection(
            context,
            BudgetPriority.fromLevel(level),
            items.where((i) => i.category.priority == level).toList(),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildTierSection(
    BuildContext context,
    BudgetPriority priority,
    List<CategorySpendingView> tierItems,
  ) {
    if (tierItems.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PriorityBadge(priority: priority),
            const SizedBox(height: 12),
            for (final item in tierItems) ...[
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onEditCategory == null
                    ? null
                    : () => onEditCategory!(item.category),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              item.category.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Row(
                            children: [
                              MoneyText(
                                amount: item.spent,
                                style: Theme.of(context).textTheme.bodySmall,
                                color: item.spent > item.category.monthlyLimit &&
                                        item.category.monthlyLimit > 0
                                    ? AppColors.overTerracotta
                                    : null,
                              ),
                              Text(
                                ' / ',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              MoneyText(
                                amount: item.category.monthlyLimit,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      BudgetProgressBar(
                        spent: item.spent,
                        limit: item.category.monthlyLimit,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }
}

class _IncomeEntryList extends StatelessWidget {
  const _IncomeEntryList({
    required this.entries,
    required this.onMarkReceived,
    required this.onDelete,
  });

  final List<IncomeEntry> entries;
  final ValueChanged<IncomeEntry> onMarkReceived;
  final ValueChanged<IncomeEntry> onDelete;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Belum ada pemasukan bulan ini. Tambahkan Gaji Pasti atau penghasilan Freelance/Sampingan.',
          ),
        ),
      );
    }

    return Column(
      children: entries.map((entry) {
        final isFixed = entry.incomeType == 'FIXED';
        final isReceived = entry.status == 'RECEIVED';
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: ListTile(
              title: Text(entry.title),
              subtitle: Text(
                '${isFixed ? "Pemasukan Pasti" : "Tambahan / Tidak Pasti"} • '
                '${isReceived ? "Sudah Masuk" : "Estimasi"}',
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    amount: entry.amount,
                    color: isReceived
                        ? AppColors.safeGreen
                        : AppColors.warningAmber,
                  ),
                  if (!isReceived)
                    GestureDetector(
                      onTap: () => onMarkReceived(entry),
                      child: Text(
                        'Tandai Masuk',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.primarySage,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                ],
              ),
              onLongPress: () => onDelete(entry),
            ),
          ),
        );
      }).toList(),
    );
  }
}
