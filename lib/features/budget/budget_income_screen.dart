import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/database/daos/finance_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/utils/period_helper.dart';
import '../../core/widgets/budget_progress_bar.dart';
import '../../core/widgets/date_time_picker_field.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/searchable_dropdown_field.dart';
import '../transactions/quick_input_sheet.dart';
import 'domain/waterfall_calculator.dart';
import 'funding_account_widgets.dart';

class BudgetIncomeScreen extends ConsumerStatefulWidget {
  const BudgetIncomeScreen({super.key});

  @override
  ConsumerState<BudgetIncomeScreen> createState() => _BudgetIncomeScreenState();
}

class _BudgetIncomeScreenState extends ConsumerState<BudgetIncomeScreen> {
  int _sectionIndex = 0; // 0 = Budget Prioritas, 1 = Kantong Dana, 2 = Pemasukan

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final periodMonth = ref.watch(currentPeriodMonthProvider);
    final summary = ref.watch(waterfallSummaryProvider);
    final incomesAsync = ref.watch(incomeEntriesProvider);
    final categoriesAsync = ref.watch(categorySpendingProvider);
    final accountsAsync = ref.watch(fundingAccountsProvider);
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Anggaran, Dana & Masuk', style: textTheme.titleLarge),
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
              tooltip: switch (_sectionIndex) {
                0 => 'Tambah Pos Anggaran',
                1 => 'Tambah Kantong Dana',
                _ => 'Tambah Pemasukan',
              },
              onPressed: () {
                if (_sectionIndex == 0) {
                  _showBudgetCategorySheet(context, householdId);
                } else if (_sectionIndex == 1) {
                  showFundingAccountSheet(context, ref, householdId);
                } else {
                  _showIncomeEntrySheet(context, householdId, periodMonth);
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.layers_outlined, size: 17),
                label: Text('Anggaran'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.account_balance_wallet_outlined, size: 17),
                label: Text('Kantong Dana'),
              ),
              ButtonSegment(
                value: 2,
                icon: Icon(Icons.payments_outlined, size: 17),
                label: Text('Pemasukan'),
              ),
            ],
            selected: {_sectionIndex},
            onSelectionChanged: (s) => setState(() => _sectionIndex = s.first),
          ),
          const SizedBox(height: 14),
          if (_sectionIndex == 0) ...[
            _WaterfallSafetyBanner(summary: summary),
            const SizedBox(height: 14),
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
                onDeleteCategory: householdId == null
                    ? null
                    : (cat) => _confirmDeleteBudgetCategory(context, cat),
                onDepositSavingFund: (cat) {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => QuickInputSheet(
                      initialTxType: 'SAVING_IN',
                      initialCategoryId: cat.id,
                      initialNote: 'Setor ${cat.name}',
                    ),
                  );
                },
                onUseSavingFund: (cat) {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => QuickInputSheet(
                      initialTxType: 'EXPENSE',
                      initialCategoryId: cat.id,
                      initialNote: 'Pakai ${cat.name}',
                    ),
                  );
                },
              ),
            ),
          ] else if (_sectionIndex == 1) ...[
            accountsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text('Gagal memuat kantong dana: $e'),
              data: (accounts) => _FundingAccountsTab(
                accounts: accounts,
                onAdd: householdId == null
                    ? null
                    : () => showFundingAccountSheet(context, ref, householdId),
                onEdit: householdId == null
                    ? null
                    : (acc) => showFundingAccountSheet(
                          context,
                          ref,
                          householdId,
                          existing: acc,
                        ),
                onTransfer: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => const QuickInputSheet(
                      initialTxType: 'TRANSFER',
                    ),
                  );
                },
              ),
            ),
          ] else ...[
            if (householdId != null)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: () => _showIncomeEntrySheet(
                    context,
                    householdId,
                    periodMonth,
                  ),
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
                accounts: accountsAsync.valueOrNull ?? const [],
                onMarkReceived: (entry) =>
                    _showConfirmReceivedDialog(context, entry),
                onEdit: householdId == null
                    ? null
                    : (entry) => _showIncomeEntrySheet(
                          context,
                          householdId,
                          periodMonth,
                          existing: entry,
                        ),
                onDelete: (entry) => _confirmDeleteIncomeEntry(context, entry),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<bool> _confirmDeleteIncomeEntry(
    BuildContext context,
    IncomeEntry entry,
  ) async {
    final isReceived = entry.status == 'RECEIVED';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Pemasukan?'),
        content: Text(
          'Pemasukan "${entry.title}" (${MoneyFormatter.formatIdr(entry.amount)}) akan dihapus.'
          '${isReceived ? '\n\nSaldo kantong dana terkait akan otomatis dikurangi kembali.' : ''}',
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

    if (confirmed == true) {
      await ref.read(appDatabaseProvider).financeDao.deleteIncomeEntry(entry.id);
      unawaited(ref.read(syncServiceProvider).flushOutbox());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pemasukan "${entry.title}" dihapus.')),
        );
      }
      return true;
    }
    return false;
  }

  Future<void> _showIncomeEntrySheet(
    BuildContext context,
    String householdId,
    String periodMonth, {
    IncomeEntry? existing,
  }) async {
    final titleController = TextEditingController(text: existing?.title ?? '');
    final amountController = TextEditingController(
      text: existing != null ? MoneyFormatter.formatDigits(existing.amount) : '',
    );
    final accounts = ref.read(fundingAccountsProvider).valueOrNull ?? const [];
    var incomeType = existing?.incomeType ?? 'FIXED';
    var isReceived = existing != null ? existing.status == 'RECEIVED' : true;
    var receivedAt = existing?.receivedAt?.toLocal() ?? DateTime.now();
    String? selectedAccountId = existing != null
        ? (accounts.any((a) => a.id == existing.accountId)
            ? existing.accountId
            : (accounts.isNotEmpty ? accounts.first.id : null))
        : (accounts.isNotEmpty ? accounts.first.id : null);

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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      existing == null ? 'Tambah Pemasukan' : 'Edit Pemasukan',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    if (existing != null)
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.overTerracotta,
                        ),
                        tooltip: 'Hapus Pemasukan',
                        onPressed: () async {
                          final deleted = await _confirmDeleteIncomeEntry(
                            ctx,
                            existing,
                          );
                          if (deleted && ctx.mounted) {
                            Navigator.of(ctx).pop();
                          }
                        },
                      ),
                  ],
                ),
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
                      if (existing == null) {
                        isReceived = incomeType == 'FIXED';
                      }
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
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Nominal (Rp)',
                  ),
                ),
                if (accounts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SearchableDropdownField<String>(
                    label: 'Masuk ke Sumber Dana',
                    hintText: 'Ketik nama bank / dompet...',
                    selectedValue: selectedAccountId,
                    options: accounts
                        .map(
                          (a) => SearchableDropdownOption<String>(
                            value: a.id,
                            label:
                                '${FundingAccountStyle.typeLabel(a.accountType)} • ${a.name}',
                            subtitle: MoneyFormatter.formatIdr(a.balance),
                            leading: Icon(
                              FundingAccountStyle.typeIcon(a.accountType),
                              size: 18,
                              color:
                                  FundingAccountStyle.typeColor(a.accountType),
                            ),
                            searchTerms: '${a.name} ${a.purpose}',
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setModalState(() => selectedAccountId = v),
                  ),
                ],
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Uang sudah diterima di rekening/kas'),
                  subtitle: Text(
                    isReceived
                        ? 'Langsung menambah Saldo Aman & saldo sumber dana'
                        : 'Disimpan sebagai Estimasi (belum dihitung saldo aman)',
                  ),
                  value: isReceived,
                  onChanged: (v) => setModalState(() => isReceived = v),
                ),
                if (isReceived) ...[
                  const SizedBox(height: 8),
                  DateTimePickerField(
                    label: 'Tanggal & Jam Diterima',
                    value: receivedAt,
                    onChanged: (dt) {
                      if (dt != null) setModalState(() => receivedAt = dt);
                    },
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () async {
                    final amount = MoneyFormatter.parseIdr(amountController.text);
                    final title = titleController.text.trim();
                    if (title.isEmpty || amount <= 0) return;

                    final dao = ref.read(appDatabaseProvider).financeDao;
                    if (existing == null) {
                      await dao.addIncomeEntry(
                        householdId: householdId,
                        title: title,
                        incomeType: incomeType,
                        periodMonth: periodMonth,
                        amount: amount,
                        isReceived: isReceived,
                        receivedAt: isReceived ? receivedAt : null,
                        accountId: selectedAccountId,
                      );
                    } else {
                      await dao.updateIncomeEntry(
                        entryId: existing.id,
                        title: title,
                        incomeType: incomeType,
                        amount: amount,
                        isReceived: isReceived,
                        receivedAt: isReceived ? receivedAt : null,
                        accountId: selectedAccountId,
                      );
                    }
                    unawaited(ref.read(syncServiceProvider).flushOutbox());
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Text(
                    existing == null ? 'Simpan Pemasukan' : 'Simpan Perubahan',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showConfirmReceivedDialog(
    BuildContext context,
    IncomeEntry entry,
  ) async {
    final amountController = TextEditingController(
      text: MoneyFormatter.formatDigits(entry.amount),
    );
    final accounts = ref.read(fundingAccountsProvider).valueOrNull ?? const [];
    String? selectedAccountId = entry.accountId ??
        (accounts.isNotEmpty ? accounts.first.id : null);
    var receivedAt = entry.receivedAt?.toLocal() ?? DateTime.now();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Konfirmasi Dana Diterima'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tandai "${entry.title}" sudah masuk?'),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Nominal Riil Diterima (Rp)',
                  ),
                ),
                const SizedBox(height: 12),
                DateTimePickerField(
                  label: 'Tanggal & Jam Diterima',
                  value: receivedAt,
                  onChanged: (dt) {
                    if (dt != null) setDialogState(() => receivedAt = dt);
                  },
                ),
                if (accounts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SearchableDropdownField<String>(
                    label: 'Masuk ke Sumber Dana',
                    selectedValue: selectedAccountId,
                    options: accounts
                        .map(
                          (a) => SearchableDropdownOption<String>(
                            value: a.id,
                            label: a.name,
                            subtitle:
                                FundingAccountStyle.typeLabel(a.accountType),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setDialogState(() => selectedAccountId = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () async {
                final parsed = MoneyFormatter.parseIdr(amountController.text);
                final actual = parsed > 0 ? parsed : entry.amount;
                await ref
                    .read(appDatabaseProvider)
                    .financeDao
                    .markIncomeReceived(
                      entryId: entry.id,
                      actualAmount: actual,
                      accountId: selectedAccountId,
                      receivedAt: receivedAt,
                    );
                unawaited(ref.read(syncServiceProvider).flushOutbox());
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Sudah Masuk'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmDeleteBudgetCategory(
    BuildContext context,
    BudgetCategory cat,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Pos Anggaran?'),
        content: Text(
          'Pos "${cat.name}" akan dihapus dari daftar anggaran aktif. '
          'Riwayat transaksi lama tetap aman tersimpan.',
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

    if (confirmed == true) {
      final db = ref.read(appDatabaseProvider);
      await db.financeDao.deleteBudgetCategory(cat.id);
      final deletedBillIds =
          await db.billDao.softDeleteLinkedBillsForCategory(cat.id);
      final notif = ref.read(notificationServiceProvider);
      for (final id in deletedBillIds) {
        await notif.cancelBillNotification(id);
      }
      unawaited(ref.read(syncServiceProvider).flushOutbox());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pos anggaran "${cat.name}" dihapus.')),
        );
      }
      return true;
    }
    return false;
  }

  Future<void> _showBudgetCategorySheet(
    BuildContext context,
    String householdId, {
    BudgetCategory? existing,
  }) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final limitController = TextEditingController(
      text: existing != null
          ? MoneyFormatter.formatDigits(existing.monthlyLimit)
          : '',
    );
    final targetController = TextEditingController(
      text: (existing != null && existing.targetAmount > 0)
          ? MoneyFormatter.formatDigits(existing.targetAmount)
          : '',
    );
    final linkedTemplate = existing != null
        ? await ref
            .read(appDatabaseProvider)
            .billDao
            .getBillTemplateByCategoryId(existing.id)
        : null;
    if (!context.mounted) return;

    var priority = existing?.priority ?? 1;
    var categoryKind = existing?.categoryKind ?? 'EXPENSE';
    var autoBillReminder =
        existing == null ? true : linkedTemplate != null;
    var reminderDay = linkedTemplate?.dueDay ?? DateTime.now().day;
    var reminderTime = linkedTemplate != null
        ? TimeOfDay(
            hour: linkedTemplate.reminderHour,
            minute: linkedTemplate.reminderMinute,
          )
        : const TimeOfDay(hour: 8, minute: 0);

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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      existing == null
                          ? 'Tambah Pos Anggaran'
                          : 'Edit Pos Anggaran',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    if (existing != null)
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.overTerracotta,
                        ),
                        tooltip: 'Hapus Pos Anggaran',
                        onPressed: () async {
                          final deleted = await _confirmDeleteBudgetCategory(
                            ctx,
                            existing,
                          );
                          if (deleted && ctx.mounted) {
                            Navigator.of(ctx).pop();
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'EXPENSE',
                      icon: Icon(Icons.shopping_bag_outlined, size: 16),
                      label: Text('Rutin'),
                    ),
                    ButtonSegment(
                      value: 'SAVING_FUND',
                      icon: Icon(Icons.savings_outlined, size: 16),
                      label: Text('Tabungan'),
                    ),
                    ButtonSegment(
                      value: 'INSTALLMENT',
                      icon: Icon(Icons.credit_score_outlined, size: 16),
                      label: Text('Cicilan'),
                    ),
                  ],
                  selected: {categoryKind},
                  onSelectionChanged: (s) => setModalState(() {
                    categoryKind = s.first;
                    if (categoryKind != 'EXPENSE' && existing == null) {
                      autoBillReminder = true;
                    }
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: switch (categoryKind) {
                      'SAVING_FUND' =>
                        'Nama Tabungan / Tujuan (mis. Dana Pendidikan)',
                      'INSTALLMENT' =>
                        'Nama Anggaran Cicilan (mis. Cicilan Motor)',
                      _ => 'Nama Pos Anggaran (mis. Belanja Dapur)',
                    },
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: limitController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: InputDecoration(
                    labelText: switch (categoryKind) {
                      'SAVING_FUND' => 'Rencana Setoran Bulanan (Rp)',
                      'INSTALLMENT' => 'Rencana Angsuran Bulanan (Rp)',
                      _ => 'Batas Anggaran Bulanan (Rp)',
                    },
                    helperText: categoryKind == 'EXPENSE'
                        ? null
                        : 'Nominal bulanan inilah yang masuk Total Anggaran & Arus Kas',
                  ),
                ),
                if (categoryKind == 'SAVING_FUND' ||
                    categoryKind == 'INSTALLMENT') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: targetController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: InputDecoration(
                      labelText: categoryKind == 'SAVING_FUND'
                          ? 'Target Total Tabungan / Acuan (Rp, opsional)'
                          : 'Target Total Pelunasan / Angsuran (Rp, opsional)',
                      helperText:
                          'Hanya acuan rencana jangka panjang, tidak membebani arus kas bulanan',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      categoryKind == 'SAVING_FUND'
                          ? 'Otomatis masuk Tagihan & Pengingat Setor'
                          : 'Otomatis masuk Tagihan & Pengingat Angsuran',
                    ),
                    subtitle: const Text(
                      'Tampil di tab Tagihan dengan notifikasi jatuh tempo tiap bulan',
                    ),
                    value: autoBillReminder,
                    onChanged: (v) =>
                        setModalState(() => autoBillReminder = v),
                  ),
                  if (autoBillReminder) ...[
                    DropdownButtonFormField<int>(
                      initialValue: reminderDay,
                      decoration: const InputDecoration(
                        labelText: 'Tanggal Pengingat Bulanan (1–31)',
                      ),
                      items: List.generate(
                        31,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('Tanggal ${i + 1}'),
                        ),
                      ),
                      onChanged: (v) {
                        if (v != null) setModalState(() => reminderDay = v);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Jam Notifikasi Pengingat'),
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
                  ],
                ],
                const SizedBox(height: 12),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('P1 Wajib')),
                    ButtonSegment(value: 2, label: Text('P2 Penting')),
                    ButtonSegment(value: 3, label: Text('P3 Fleksibel')),
                  ],
                  selected: {priority},
                  onSelectionChanged: (s) =>
                      setModalState(() => priority = s.first),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final name = nameController.text.trim();
                    final limit = MoneyFormatter.parseIdr(limitController.text);
                    final target = categoryKind == 'EXPENSE'
                        ? 0
                        : MoneyFormatter.parseIdr(targetController.text);
                    if (name.isEmpty) return;

                    final db = ref.read(appDatabaseProvider);
                    final notif = ref.read(notificationServiceProvider);
                    final savedCatId = await db.financeDao.upsertBudgetCategory(
                      id: existing?.id,
                      householdId: householdId,
                      name: name,
                      priority: priority,
                      monthlyLimit: limit,
                      targetAmount: target,
                      categoryKind: categoryKind,
                      iconKey: switch (categoryKind) {
                        'SAVING_FUND' => 'savings',
                        'INSTALLMENT' => 'credit_score',
                        _ => (existing?.iconKey == 'savings' ||
                                existing?.iconKey == 'credit_score')
                            ? 'wallet'
                            : (existing?.iconKey ?? 'wallet'),
                      },
                    );

                    if ((categoryKind == 'SAVING_FUND' ||
                            categoryKind == 'INSTALLMENT') &&
                        autoBillReminder &&
                        (limit > 0 || target > 0)) {
                      final linkedInst =
                          await db.billDao.upsertLinkedBillForCategory(
                        householdId: householdId,
                        categoryId: savedCatId,
                        title: name,
                        monthlyAmount: limit,
                        categoryKind: categoryKind,
                        targetAmount: target > 0 ? target : null,
                        dueDay: reminderDay,
                        reminderHour: reminderTime.hour,
                        reminderMinute: reminderTime.minute,
                      );
                      if (linkedInst != null) {
                        await notif.scheduleBillNotification(linkedInst);
                      }
                    } else {
                      final removedIds = await db.billDao
                          .softDeleteLinkedBillsForCategory(savedCatId);
                      for (final id in removedIds) {
                        await notif.cancelBillNotification(id);
                      }
                    }

                    unawaited(ref.read(syncServiceProvider).flushOutbox());
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Simpan Pos Anggaran'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FundingAccountsTab extends StatelessWidget {
  const _FundingAccountsTab({
    required this.accounts,
    required this.onAdd,
    required this.onEdit,
    required this.onTransfer,
  });

  final List<FundingAccount> accounts;
  final VoidCallback? onAdd;
  final ValueChanged<FundingAccount>? onEdit;
  final VoidCallback onTransfer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final totalBalance = accounts.fold<int>(0, (sum, a) => sum + a.balance);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: AppColors.primarySageSoft,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Gabungan Sumber Dana',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.primarySage,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                MoneyText(
                  amount: totalBalance,
                  style: textTheme.headlineMedium,
                  color: AppColors.primarySage,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (onAdd != null)
                      FilledButton.icon(
                        onPressed: onAdd,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Tambah Kantong'),
                      ),
                    OutlinedButton.icon(
                      onPressed: onTransfer,
                      icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                      label: const Text('Pindah Saldo'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (accounts.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Belum ada sumber dana. Tambahkan Tunai, E-Wallet, atau Rekening Bank.',
              ),
            ),
          )
        else
          for (final acc in accounts) ...[
            _FundingAccountCard(
              account: acc,
              onTap: onEdit == null ? null : () => onEdit!(acc),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _FundingAccountCard extends StatelessWidget {
  const _FundingAccountCard({required this.account, this.onTap});

  final FundingAccount account;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = FundingAccountStyle.typeColor(account.accountType);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  FundingAccountStyle.typeIcon(account.accountType),
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.name,
                            style: textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            FundingAccountStyle.typeLabel(account.accountType),
                            style: textTheme.labelSmall?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (account.purpose.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Peruntukan: ${account.purpose}',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    amount: account.balance,
                    color: account.balance >= 0
                        ? color
                        : AppColors.overTerracotta,
                  ),
                  Text(
                    'Ketuk edit',
                    style: textTheme.labelSmall,
                  ),
                ],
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
    final textTheme = Theme.of(context).textTheme;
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
        borderRadius: BorderRadius.circular(16),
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
                  style: textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _SummaryMetricRow(
            label: 'Total Budget P1 (Wajib)',
            amount: summary.p1.budgetLimit,
          ),
          const SizedBox(height: 4),
          _SummaryMetricRow(
            label: 'Total Budget P2 (Penting)',
            amount: summary.p2.budgetLimit,
          ),
          const SizedBox(height: 4),
          _SummaryMetricRow(
            label: 'Total Budget P3 (Fleksibel)',
            amount: summary.p3.budgetLimit,
          ),
          const Divider(height: 14),
          _SummaryMetricRow(
            label: 'Total Semua Anggaran (Bulanan)',
            amount: summary.totalBudgeted,
            bold: true,
            color: AppColors.primarySage,
          ),
          const SizedBox(height: 4),
          _SummaryMetricRow(
            label: 'Rencana Pemasukan Bulan Ini',
            amount: summary.totalPlannedIncome,
          ),
          const SizedBox(height: 4),
          _SummaryMetricRow(
            label: 'Proyeksi Sisa Rencana Arus Kas',
            amount: summary.plannedCashflowSurplus,
            signed: true,
            bold: true,
            color: summary.plannedCashflowSurplus >= 0
                ? AppColors.safeGreen
                : AppColors.overTerracotta,
          ),
        ],
      ),
    );
  }
}

class _SummaryMetricRow extends StatelessWidget {
  const _SummaryMetricRow({
    required this.label,
    required this.amount,
    this.bold = false,
    this.signed = false,
    this.color,
  });

  final String label;
  final int amount;
  final bool bold;
  final bool signed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: bold
                ? textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)
                : textTheme.bodySmall,
          ),
        ),
        MoneyText(
          amount: amount,
          signed: signed,
          color: color,
          style: bold ? textTheme.titleSmall : textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _PriorityBudgetList extends StatelessWidget {
  const _PriorityBudgetList({
    required this.items,
    required this.onEditCategory,
    required this.onDeleteCategory,
    required this.onDepositSavingFund,
    required this.onUseSavingFund,
  });

  final List<CategorySpendingView> items;
  final ValueChanged<BudgetCategory>? onEditCategory;
  final ValueChanged<BudgetCategory>? onDeleteCategory;
  final ValueChanged<BudgetCategory> onDepositSavingFund;
  final ValueChanged<BudgetCategory> onUseSavingFund;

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

    final tierLimit = tierItems.fold<int>(
      0,
      (sum, item) => sum + item.category.monthlyLimit,
    );
    final tierRealized = tierItems.fold<int>(
      0,
      (sum, item) =>
          sum +
          (item.category.categoryKind == 'SAVING_FUND'
              ? item.savedInPeriod
              : item.spent),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                PriorityBadge(priority: priority),
                Text(
                  '${MoneyFormatter.formatIdr(tierRealized)} / ${MoneyFormatter.formatIdr(tierLimit)}',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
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
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.category.name,
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (item.category.categoryKind == 'SAVING_FUND' ||
                                    item.category.categoryKind ==
                                        'INSTALLMENT') ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: item.category.categoryKind ==
                                              'SAVING_FUND'
                                          ? AppColors.sunnyGoldSoft
                                          : AppColors.skyBlue
                                              .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.category.categoryKind ==
                                              'SAVING_FUND'
                                          ? 'Tabungan'
                                          : 'Cicilan',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: item.category.categoryKind ==
                                                    'SAVING_FUND'
                                                ? AppColors.warningAmber
                                                : AppColors.skyBlue,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (onDeleteCategory != null)
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                              ),
                              color: AppColors.overTerracotta,
                              tooltip: 'Hapus Pos Anggaran',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              onPressed: () =>
                                  onDeleteCategory!(item.category),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              MoneyText(
                                amount: item.category.categoryKind ==
                                        'SAVING_FUND'
                                    ? item.savedInPeriod
                                    : item.spent,
                                style: Theme.of(context).textTheme.bodySmall,
                                color: item.category.categoryKind !=
                                            'SAVING_FUND' &&
                                        item.spent >
                                            item.category.monthlyLimit &&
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
                              Text(
                                item.category.categoryKind == 'EXPENSE'
                                    ? ''
                                    : ' /bln',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                          if (item.category.targetAmount > 0)
                            Text(
                              'Target: ${MoneyFormatter.formatIdr(item.category.targetAmount)}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                        ],
                      ),
                      if (item.category.categoryKind == 'SAVING_FUND') ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () =>
                                  onDepositSavingFund(item.category),
                              child: const Text('+ Setor'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: AppColors.overTerracotta,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () => onUseSavingFund(item.category),
                              child: const Text('- Pakai'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 6),
                      BudgetProgressBar(
                        spent: item.category.categoryKind == 'SAVING_FUND'
                            ? item.savedInPeriod
                            : item.spent,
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
    required this.accounts,
    required this.onMarkReceived,
    required this.onEdit,
    required this.onDelete,
  });

  final List<IncomeEntry> entries;
  final List<FundingAccount> accounts;
  final ValueChanged<IncomeEntry> onMarkReceived;
  final ValueChanged<IncomeEntry>? onEdit;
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

    final accMap = {for (final a in accounts) a.id: a.name};

    return Column(
      children: entries.map((entry) {
        final isFixed = entry.incomeType == 'FIXED';
        final isReceived = entry.status == 'RECEIVED';
        final accName =
            entry.accountId != null ? accMap[entry.accountId] : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onEdit == null ? null : () => onEdit!(entry),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              isFixed
                                  ? 'Pemasukan Pasti'
                                  : 'Tambahan / Tidak Pasti',
                              isReceived ? 'Sudah Masuk' : 'Estimasi',
                              if (isReceived)
                                DateFormat('dd MMM yyyy • HH:mm', 'id_ID')
                                    .format(
                                  (entry.receivedAt ?? entry.createdAt)
                                      .toLocal(),
                                ),
                              if (accName != null) accName,
                            ].join(' • '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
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
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Tandai Masuk',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: AppColors.primarySage,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (onEdit != null)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        color: AppColors.primarySage,
                        tooltip: 'Edit Pemasukan',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => onEdit!(entry),
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      color: AppColors.overTerracotta,
                      tooltip: 'Hapus Pemasukan',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onDelete(entry),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
