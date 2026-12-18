import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/database/daos/achievement_dao.dart';
import '../../core/database/daos/finance_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/utils/period_helper.dart';
import '../../core/widgets/budget_progress_bar.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../achievements/domain/achievement_calculator.dart';
import '../transactions/quick_input_sheet.dart';
import 'domain/monthly_report_calculator.dart';
import 'domain/monthly_report_exporter.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  void _shiftMonth(WidgetRef ref, String currentPeriod, int deltaMonths) {
    final parts = currentPeriod.split('-');
    final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]) + deltaMonths);
    ref.read(currentPeriodMonthProvider.notifier).state =
        DateFormat('yyyy-MM').format(dt);
  }

  Future<void> _shareText(
    BuildContext context,
    String householdName,
    MonthlyReportData report,
  ) async {
    final text = MonthlyReportExporter.buildWhatsAppSummary(
      householdName: householdName,
      report: report,
    );
    await Clipboard.setData(ClipboardData(text: text));
    await Share.share(text, subject: 'Laporan Keuangan $householdName');
  }

  Future<void> _sharePdf(
    BuildContext context,
    String householdName,
    MonthlyReportData report,
  ) async {
    final bytes = await MonthlyReportExporter.buildPdfBytes(
      householdName: householdName,
      report: report,
    );
    await Share.shareXFiles(
      [
        XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
          name: 'laporan-zaynaku-${report.periodMonth}.pdf',
        ),
      ],
      subject: 'Laporan Keuangan $householdName (${report.periodMonth})',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final household = ref.watch(activeHouseholdProvider).valueOrNull;
    final householdName = household?.name ?? 'Keluarga';
    final report = ref.watch(monthlyReportProvider);
    final wf = report.waterfall;
    final achievements = ref.watch(achievementEvaluationsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('Laporan & Target', style: textTheme.titleLarge),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: 'Pengaturan Notifikasi Target & Pengingat',
            onPressed: () => _showNotificationPrefsSheet(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Bagikan Ringkasan Teks',
            onPressed: () => _shareText(context, householdName, report),
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Export PDF',
            onPressed: () => _sharePdf(context, householdName, report),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          // Month Switcher
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => _shiftMonth(ref, report.periodMonth, -1),
                  ),
                  Text(
                    PeriodHelper.formatPeriodLabel(report.periodMonth),
                    style: textTheme.titleMedium,
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: () => _shiftMonth(ref, report.periodMonth, 1),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 1. Arus Kas Uang Bersih & Uang Bebas
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Arus Kas & Uang Bebas', style: textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: (report.freeCash >= 0
                              ? AppColors.primarySage
                              : AppColors.overTerracotta)
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: (report.freeCash >= 0
                                ? AppColors.primarySage
                                : AppColors.overTerracotta)
                            .withValues(alpha: 0.28),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Uang Bebas (Siap Dialokasikan Bebas)',
                          style: textTheme.labelMedium?.copyWith(
                            color: report.freeCash >= 0
                                ? AppColors.primarySage
                                : AppColors.overTerracotta,
                          ),
                        ),
                        const SizedBox(height: 4),
                        MoneyText(
                          amount: report.freeCash,
                          signed: true,
                          style: textTheme.headlineMedium,
                          color: report.freeCash >= 0
                              ? AppColors.primarySage
                              : AppColors.overTerracotta,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Angka bersih dari saldo kantong dana & arus kas setelah tagihan belum dibayar dan sisa rencana pos anggaran bulanan.',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: () => context.push('/assets'),
                          icon: const Icon(Icons.trending_up_rounded, size: 18),
                          label: const Text('Alokasikan ke Aset / Investasi'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ReportLine(
                    label: 'Total Saldo Kantong Dana (Tunai, E-Wallet, Bank)',
                    amount: wf.totalFundingBalance,
                    bold: true,
                    color: AppColors.primarySage,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Pemasukan Pasti (Masuk)',
                    amount: wf.fixedReceived,
                    color: AppColors.safeGreen,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Pemasukan Tambahan (Masuk)',
                    amount: wf.variableReceived,
                    color: AppColors.priority2,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Total Pemasukan Terealisasi',
                    amount: wf.totalReceivedIncome,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Pengeluaran & Tabungan Bulan Ini',
                    amount: wf.totalOutflow,
                    color: AppColors.overTerracotta,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Arus Kas Bulan Ini (Masuk − Keluar)',
                    amount: report.netCashflow,
                    signed: true,
                    color: report.netCashflow >= 0
                        ? AppColors.safeGreen
                        : AppColors.overTerracotta,
                  ),
                  const Divider(height: 18),
                  _ReportLine(
                    label: 'Total Saldo Tersedia Saat Ini',
                    amount: report.availableCashBeforeBills,
                    bold: true,
                    color: report.availableCashBeforeBills >= 0
                        ? AppColors.primarySage
                        : AppColors.overTerracotta,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: '(-) Tagihan Belum Tertunaikan',
                    amount: report.totalUnpaidBillsAmount,
                    color: AppColors.warningAmber,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Uang Bersih (Setelah Kewajiban)',
                    amount: report.safeBalanceAfterUnpaidBills,
                    signed: true,
                    bold: true,
                    color: report.safeBalanceAfterUnpaidBills >= 0
                        ? AppColors.safeGreen
                        : AppColors.overTerracotta,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: '(-) Cadangan Sisa Pos Anggaran Bulanan',
                    amount: report.remainingBudgetCommitment,
                    color: AppColors.priority3,
                  ),
                  const Divider(height: 18),
                  _ReportLine(
                    label: 'Rencana Pemasukan Bulan Ini',
                    amount: wf.totalPlannedIncome,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: '(-) Total Anggaran Bulanan (P1+P2+P3)',
                    amount: wf.totalBudgeted,
                    color: AppColors.priority2,
                  ),
                  const SizedBox(height: 6),
                  _ReportLine(
                    label: 'Proyeksi Sisa Rencana Arus Kas',
                    amount: report.plannedCashflowSurplus,
                    signed: true,
                    bold: true,
                    color: report.plannedCashflowSurplus >= 0
                        ? AppColors.safeGreen
                        : AppColors.overTerracotta,
                  ),
                  if (wf.totalEstimatedPending > 0) ...[
                    const Divider(height: 18),
                    _ReportLine(
                      label: 'Estimasi Tambahan Belum Masuk',
                      amount: wf.totalEstimatedPending,
                      color: AppColors.warningAmber,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Monitor Dana Tabungan & Tujuan (Terkumpul vs Terpakai)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Monitor Dana Tabungan & Tujuan',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(24),
                              ),
                            ),
                            builder: (_) => const QuickInputSheet(
                              initialTxType: 'SAVING_IN',
                            ),
                          );
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Setor Dana'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (report.savingFunds.isEmpty)
                    Text(
                      'Belum ada pos bertipe Tabungan / Tujuan. Tandai kategori seperti Tabungan atau Dana Pendidikan di tab Anggaran.',
                      style: textTheme.bodySmall,
                    )
                  else
                    for (final fund in report.savingFunds) ...[
                      _SavingFundTile(fund: fund),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. Tagihan Belum Ditunaikan
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Tagihan Belum Ditunaikan (${report.unpaidBills.length})',
                        style: textTheme.titleMedium,
                      ),
                      MoneyText(
                        amount: report.totalUnpaidBillsAmount,
                        color: report.unpaidBills.isEmpty
                            ? AppColors.safeGreen
                            : AppColors.overTerracotta,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (report.unpaidBills.isEmpty)
                    Text(
                      'Tidak ada tagihan tertunda saat ini.',
                      style: textTheme.bodySmall,
                    )
                  else
                    for (final bill in report.unpaidBills)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(bill.title, style: textTheme.bodyMedium),
                                  Text(
                                    'Jatuh tempo ${DateFormat('dd MMM yyyy', 'id_ID').format(bill.dueAt.toLocal())}',
                                    style: textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            MoneyText(
                              amount: bill.estimatedAmount,
                              color: AppColors.overTerracotta,
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  builder: (_) => QuickInputSheet(
                                    billInstanceId: bill.id,
                                    initialAmount: bill.estimatedAmount,
                                    initialCategoryId: bill.categoryId,
                                    initialNote: bill.title,
                                  ),
                                );
                              },
                              child: const Text('Bayar'),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 4. Pengeluaran Over-Budget
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pengeluaran Over-Budget (${report.overBudgetItems.length})',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  if (report.overBudgetItems.isEmpty)
                    Text(
                      'Bagus! Tidak ada pos anggaran yang melewati batas bulan ini.',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.safeGreen,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else
                    for (final item in report.overBudgetItems)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            PriorityBadge(
                              priority: BudgetPriority.fromLevel(item.priority),
                              compact: true,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.categoryName,
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'Realisasi ${MoneyFormatter.formatIdr(item.spent)} / Batas ${MoneyFormatter.formatIdr(item.limit)}',
                                    style: textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                MoneyText(
                                  amount: item.overAmount,
                                  signed: true,
                                  color: AppColors.overTerracotta,
                                ),
                                Text(
                                  '+${item.overPercent.toStringAsFixed(0)}%',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.overTerracotta,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 5. Breakdown Per Prioritas
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Realisasi Per Prioritas', style: textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _TierProgress(
                    priority: BudgetPriority.p1,
                    spent: wf.p1.totalRealized,
                    limit: wf.p1.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _TierProgress(
                    priority: BudgetPriority.p2,
                    spent: wf.p2.totalRealized,
                    limit: wf.p2.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _TierProgress(
                    priority: BudgetPriority.p3,
                    spent: wf.p3.totalRealized,
                    limit: wf.p3.budgetLimit,
                  ),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Semua Anggaran',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${MoneyFormatter.formatIdr(wf.totalOutflow)} / ${MoneyFormatter.formatIdr(wf.totalBudgeted)}',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primarySage,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  BudgetProgressBar(
                    spent: wf.totalOutflow,
                    limit: wf.totalBudgeted,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 6. Target Achievement Mingguan & Bulanan
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Target Achievement Mingguan & Bulanan',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  for (final item in achievements)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _AchievementTile(item: item),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showNotificationPrefsSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final dao = ref.read(appDatabaseProvider).achievementDao;
    var prefs = await dao.getNotificationPreferences();
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Pengaturan Notifikasi Emosional',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notifikasi Cantik (Apresiasi Target)'),
                subtitle: const Text(
                  'Beri ucapan selamat saat target mingguan atau bulanan tercapai.',
                ),
                value: prefs.celebrationEnabled,
                onChanged: (v) {
                  setModalState(() {
                    prefs = NotificationPreferences(
                      celebrationEnabled: v,
                      sadReminderEnabled: prefs.sadReminderEnabled,
                      quietStartMinutes: prefs.quietStartMinutes,
                      quietEndMinutes: prefs.quietEndMinutes,
                    );
                  });
                },
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notifikasi Sedih (Pengingat Lembut)'),
                subtitle: const Text(
                  'Ingatkan dengan lembut jika >=2 hari tidak mencatat (jeda minimal 48 jam, bebas jam tidur 21:30–07:30).',
                ),
                value: prefs.sadReminderEnabled,
                onChanged: (v) {
                  setModalState(() {
                    prefs = NotificationPreferences(
                      celebrationEnabled: prefs.celebrationEnabled,
                      sadReminderEnabled: v,
                      quietStartMinutes: prefs.quietStartMinutes,
                      quietEndMinutes: prefs.quietEndMinutes,
                    );
                  });
                },
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  await dao.saveNotificationPreferences(prefs);
                  ref.invalidate(notificationPreferencesProvider);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Simpan Pengaturan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SavingFundTile extends StatelessWidget {
  const _SavingFundTile({required this.fund});

  final SavingFundView fund;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final usedRatio = fund.totalCollected <= 0
        ? (fund.totalSpent > 0 ? 1.0 : 0.0)
        : (fund.totalSpent / fund.totalCollected).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.sunnyGoldSoft.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.sunnyGold.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.savings_rounded,
                  size: 18, color: AppColors.sunnyGold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(fund.category.name, style: textTheme.titleSmall),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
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
                      initialTxType: 'SAVING_IN',
                      initialCategoryId: fund.category.id,
                      initialNote: 'Setor ${fund.category.name}',
                    ),
                  );
                },
                child: const Text('+ Setor'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: AppColors.overTerracotta,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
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
                      initialTxType: 'EXPENSE',
                      initialCategoryId: fund.category.id,
                      initialNote: 'Pakai ${fund.category.name}',
                    ),
                  );
                },
                child: const Text('- Pakai'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _FundMetric(
                  label: 'Terkumpul',
                  amount: fund.totalCollected,
                  color: AppColors.safeGreen,
                ),
              ),
              Expanded(
                child: _FundMetric(
                  label: 'Terpakai',
                  amount: fund.totalSpent,
                  color: AppColors.overTerracotta,
                ),
              ),
              Expanded(
                child: _FundMetric(
                  label: 'Sisa Dana',
                  amount: fund.availableBalance,
                  color: fund.availableBalance >= 0
                      ? AppColors.primarySage
                      : AppColors.overTerracotta,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: usedRatio,
              minHeight: 7,
              backgroundColor: AppColors.safeGreen.withValues(alpha: 0.18),
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.overTerracotta,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Bulan ini: +${MoneyFormatter.formatIdr(fund.periodCollected)} setor • ${MoneyFormatter.formatIdr(fund.periodSpent)} terpakai'
            '${fund.category.monthlyLimit > 0 ? " • Rencana ${MoneyFormatter.formatIdr(fund.category.monthlyLimit)}/bln" : ""}'
            '${fund.category.targetAmount > 0 ? " • Target ${MoneyFormatter.formatIdr(fund.category.targetAmount)}" : ""}',
            style: textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _FundMetric extends StatelessWidget {
  const _FundMetric({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        MoneyText(
          amount: amount,
          color: color,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.item});

  final AchievementEvaluation item;

  @override
  Widget build(BuildContext context) {
    final color = item.isAchieved ? AppColors.safeGreen : AppColors.priority2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          item.isAchieved
              ? Icons.emoji_events_rounded
              : Icons.flag_outlined,
          color: color,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${item.title} (${item.periodType == "WEEKLY" ? "Mingguan" : "Bulanan"})',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  Text(
                    '${item.progress}/${item.target}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(item.description, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportLine extends StatelessWidget {
  const _ReportLine({
    required this.label,
    required this.amount,
    this.color,
    this.signed = false,
    this.bold = false,
  });

  final String label;
  final int amount;
  final Color? color;
  final bool signed;
  final bool bold;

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
          style: bold ? textTheme.titleMedium : textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _TierProgress extends StatelessWidget {
  const _TierProgress({
    required this.priority,
    required this.spent,
    required this.limit,
  });

  final BudgetPriority priority;
  final int spent;
  final int limit;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            PriorityBadge(priority: priority),
            Text(
              '${MoneyFormatter.formatIdr(spent)} / ${MoneyFormatter.formatIdr(limit)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 6),
        BudgetProgressBar(spent: spent, limit: limit),
      ],
    );
  }
}
