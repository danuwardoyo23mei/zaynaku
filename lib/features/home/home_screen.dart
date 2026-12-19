import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../core/database/app_database.dart';
import '../../core/database/daos/bill_dao.dart';
import '../../core/database/daos/finance_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/utils/period_helper.dart';
import '../../core/widgets/budget_progress_bar.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/sync_status_chip.dart';
import '../auth_household/household_settings_sheet.dart';
import '../budget/funding_account_widgets.dart';
import '../budget/domain/waterfall_calculator.dart';
import '../transactions/quick_input_sheet.dart';
import '../transactions/receipt_helper.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final household = ref.watch(activeHouseholdProvider).valueOrNull;
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final periodMonth = ref.watch(currentPeriodMonthProvider);
    final summary = ref.watch(waterfallSummaryProvider);
    final (syncState, pendingCount) = ref.watch(syncVisualStateProvider);
    final recentTxs = ref.watch(recentTransactionsProvider).valueOrNull ?? const [];
    final accounts = ref.watch(fundingAccountsProvider).valueOrNull ?? const [];
    final incomes = ref.watch(incomeEntriesProvider).valueOrNull ?? const [];
    final categories =
        ref.watch(categorySpendingProvider).valueOrNull ?? const [];
    final allBills =
        ref.watch(billsWithTemplatesProvider).valueOrNull ?? const [];
    final netWorth = ref.watch(netWorthSummaryProvider);
    final achievements = ref.watch(achievementEvaluationsProvider);
    final weeklyStreak = achievements.first;

    final upcomingBills = allBills
        .where((b) => b.instance.status != 'PAID')
        .toList()
      ..sort((a, b) => a.instance.dueAt.compareTo(b.instance.dueAt));

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.sunnyGoldSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.sunnyGold.withValues(alpha: 0.4),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.asset(
                  'assets/images/zaynaku_logo.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    household?.name ?? 'Zaynaku',
                    style: textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    PeriodHelper.formatPeriodLabel(periodMonth),
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          SyncStatusChip(
            state: syncState,
            pendingCount: pendingCount,
            onTap: () async {
              final sync = ref.read(syncServiceProvider);
              await sync.syncNow();
              if (!context.mounted) return;
              final err = sync.lastErrorMessage;
              final msg = err != null
                  ? 'Sinkronisasi tertunda: $err'
                  : (sync.isOnline
                      ? 'Sinkronisasi dua arah dengan cloud selesai.'
                      : 'Perangkat sedang offline.');
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(msg)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.trending_up_rounded),
            tooltip: 'Pantau Aset & Investasi',
            onPressed: () => context.push('/assets'),
          ),
          IconButton(
            icon: const Icon(Icons.group_outlined),
            tooltip: 'Ruang Keluarga & Undangan',
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                shape: const RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(24)),
                ),
                builder: (_) => const HouseholdSettingsSheet(),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: [
          // 1. Bright Hero Safe-to-Spend Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0E9F6E),
                  Color(0xFF16B884),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primarySage.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Sisa Saldo Aman Saat Ini',
                        style: textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.wb_sunny_rounded,
                      color: AppColors.sunnyGoldSoft,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                MoneyText(
                  amount: summary.safeToSpend,
                  style: textTheme.headlineMedium?.copyWith(
                    fontSize: 28,
                    color: Colors.white,
                  ),
                  color: Colors.white,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _HeroMiniStat(
                        label: 'Saldo Kantong Dana',
                        amount: summary.totalFundingBalance,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _HeroMiniStat(
                        label: 'Pemasukan Bulan Ini',
                        amount: summary.totalReceivedIncome,
                      ),
                    ),
                  ],
                ),
                if (summary.totalEstimatedPending > 0) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Estimasi Belum Masuk:',
                        style: textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                      MoneyText(
                        amount: summary.totalEstimatedPending,
                        style: textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        color: AppColors.sunnyGoldSoft,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Neraca Sederhana (Pemasukan vs Pengeluaran dengan Rincian)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Neraca Sederhana', style: textTheme.titleMedium),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (summary.safeToSpend >= 0
                                  ? AppColors.safeGreen
                                  : AppColors.overTerracotta)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: MoneyText(
                          amount: summary.safeToSpend,
                          signed: true,
                          style: textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          color: summary.safeToSpend >= 0
                              ? AppColors.safeGreen
                              : AppColors.overTerracotta,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySageSoft.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Saldo Kantong Dana',
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        MoneyText(
                          amount: summary.totalFundingBalance,
                          color: AppColors.primarySage,
                          style: textTheme.titleSmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _BalanceDetailTile(
                          title: 'Total Pemasukan',
                          amount: summary.totalReceivedIncome,
                          color: AppColors.safeGreen,
                          icon: Icons.south_west_rounded,
                          onTapDetail: () => _showIncomeBreakdownSheet(
                            context,
                            incomes,
                            accounts,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _BalanceDetailTile(
                          title: 'Total Pengeluaran',
                          amount: summary.totalOutflow,
                          color: AppColors.overTerracotta,
                          icon: Icons.north_east_rounded,
                          onTapDetail: () => _showExpenseByPrioritySheet(
                            context,
                            summary,
                            categories,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Arus Kas Bulan Ini (Masuk − Keluar)',
                        style: textTheme.bodySmall,
                      ),
                      MoneyText(
                        amount: summary.monthlyNetCashflow,
                        signed: true,
                        style: textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        color: summary.monthlyNetCashflow >= 0
                            ? AppColors.safeGreen
                            : AppColors.overTerracotta,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Pembagian Sumber Dana (Tunai, E-Wallet, Rekening)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Kantong Sumber Dana', style: textTheme.titleMedium),
                      if (householdId != null)
                        TextButton.icon(
                          onPressed: () => showFundingAccountSheet(
                            context,
                            ref,
                            householdId,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Tambah'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (accounts.isEmpty)
                    Text(
                      'Belum ada kantong dana. Tambahkan Tunai, E-Wallet, atau Rekening.',
                      style: textTheme.bodySmall,
                    )
                  else
                    SizedBox(
                      height: 106,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: accounts.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, idx) {
                          final acc = accounts[idx];
                          final color =
                              FundingAccountStyle.typeColor(acc.accountType);
                          return InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: householdId == null
                                ? null
                                : () => showFundingAccountSheet(
                                      context,
                                      ref,
                                      householdId,
                                      existing: acc,
                                    ),
                            child: Container(
                              width: 164,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        FundingAccountStyle.typeIcon(
                                          acc.accountType,
                                        ),
                                        size: 16,
                                        color: color,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          FundingAccountStyle.typeLabel(
                                            acc.accountType,
                                          ),
                                          style: textTheme.labelSmall?.copyWith(
                                            color: color,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    acc.name,
                                    style: textTheme.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  MoneyText(
                                    amount: acc.balance,
                                    color: acc.balance >= 0
                                        ? color
                                        : AppColors.overTerracotta,
                                    style: textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. Kekayaan Bersih & Pantau Aset / Investasi
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => context.push('/assets'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: AppColors.skyBlue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.trending_up_rounded,
                                color: AppColors.skyBlue,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Aset & Kekayaan Bersih',
                              style: textTheme.titleMedium,
                            ),
                          ],
                        ),
                        TextButton(
                          onPressed: () => context.push('/assets'),
                          child: const Text('Kelola Aset'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    MoneyText(
                      amount: netWorth.netWorth,
                      style: textTheme.titleLarge,
                      color: netWorth.netWorth >= 0
                          ? AppColors.skyBlue
                          : AppColors.overTerracotta,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aset & Investasi: ${MoneyFormatter.formatIdr(netWorth.totalAssetsValue)} • '
                      'Sisa Cicilan: ${MoneyFormatter.formatIdr(netWorth.totalInstallmentDebt)}',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 5. Tagihan Akan Jatuh Tempo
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
                        'Tagihan Akan Jatuh Tempo',
                        style: textTheme.titleMedium,
                      ),
                      TextButton(
                        onPressed: () => context.go('/bills'),
                        child: const Text('Kelola'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (upcomingBills.isEmpty)
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outline_rounded,
                          color: AppColors.safeGreen,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Semua tagihan saat ini aman! Tidak ada tagihan menunggu.',
                            style: textTheme.bodySmall,
                          ),
                        ),
                      ],
                    )
                  else
                    for (final billItem in upcomingBills.take(3)) ...[
                      _HomeDueBillRow(item: billItem),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 5. Priority Health Overview
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ringkasan Prioritas Anggaran', style: textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _PriorityRow(
                    priority: BudgetPriority.p1,
                    spent: summary.p1.totalRealized,
                    limit: summary.p1.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _PriorityRow(
                    priority: BudgetPriority.p2,
                    spent: summary.p2.totalRealized,
                    limit: summary.p2.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _PriorityRow(
                    priority: BudgetPriority.p3,
                    spent: summary.p3.totalRealized,
                    limit: summary.p3.budgetLimit,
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
                      Row(
                        children: [
                          MoneyText(
                            amount: summary.totalOutflow,
                            style: textTheme.bodySmall,
                            color: summary.totalBudgeted > 0 &&
                                    summary.totalOutflow > summary.totalBudgeted
                                ? AppColors.overTerracotta
                                : null,
                          ),
                          Text(' / ', style: textTheme.bodySmall),
                          MoneyText(
                            amount: summary.totalBudgeted,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            color: AppColors.primarySage,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  BudgetProgressBar(
                    spent: summary.totalOutflow,
                    limit: summary.totalBudgeted,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 6. Weekly Achievement Streak Card
          Card(
            color: AppColors.sunnyGoldSoft.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (weeklyStreak.isAchieved
                              ? AppColors.safeGreen
                              : AppColors.sunnyGold)
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      weeklyStreak.isAchieved
                          ? Icons.verified_rounded
                          : Icons.emoji_events_rounded,
                      color: weeklyStreak.isAchieved
                          ? AppColors.safeGreen
                          : AppColors.sunnyGold,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${weeklyStreak.title} (${weeklyStreak.progress}/${weeklyStreak.target} hari)',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          weeklyStreak.isAchieved
                              ? 'Target mingguan tercapai! Pertahankan ya.'
                              : 'Catat transaksi atau klik Nihil jika hari ini tidak jajan.',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () async {
                      await ref
                          .read(appDatabaseProvider)
                          .financeDao
                          .recordNihilSpendingToday();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Hari ini dicatat nihil pengeluaran!'),
                          ),
                        );
                      }
                    },
                    child: const Text('Nihil'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 7. 3 Transaksi Terakhir + Tombol Lihat Semua Transaksi
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('3 Transaksi Terakhir', style: textTheme.titleMedium),
                      TextButton.icon(
                        onPressed: () => context.push('/transactions'),
                        icon: const Icon(Icons.list_alt_rounded, size: 18),
                        label: const Text('Lihat Semua'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (recentTxs.isEmpty)
                    Text(
                      'Belum ada catatan transaksi. Tekan tombol + di bawah untuk mencatat.',
                      style: textTheme.bodySmall,
                    )
                  else ...[
                    for (final item in recentTxs.take(3))
                      _HomeRecentTxRow(item: item),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => context.push('/transactions'),
                        child: const Text('Lihat Semua Transaksi'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showIncomeBreakdownSheet(
    BuildContext context,
    List<IncomeEntry> incomes,
    List<FundingAccount> accounts,
  ) {
    final accountMap = {for (final a in accounts) a.id: a.name};
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rincian Semua Pemasukan',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Semua sumber pemasukan keluarga pada periode ini',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (incomes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('Belum ada catatan pemasukan pada bulan ini.'),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: incomes.length,
                    separatorBuilder: (_, __) => const Divider(height: 12),
                    itemBuilder: (_, idx) {
                      final entry = incomes[idx];
                      final isReceived = entry.status == 'RECEIVED';
                      final accName = entry.accountId != null
                          ? accountMap[entry.accountId]
                          : null;
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.title,
                                  style: Theme.of(ctx).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    entry.incomeType == 'FIXED'
                                        ? 'Pasti'
                                        : 'Tambahan',
                                    isReceived ? 'Sudah Masuk' : 'Estimasi',
                                    if (isReceived)
                                      DateFormat('dd MMM • HH:mm', 'id_ID')
                                          .format(
                                        (entry.receivedAt ?? entry.createdAt)
                                            .toLocal(),
                                      ),
                                    if (accName != null) accName,
                                  ].join(' • '),
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          MoneyText(
                            amount: entry.amount,
                            color: isReceived
                                ? AppColors.safeGreen
                                : AppColors.warningAmber,
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showExpenseByPrioritySheet(
    BuildContext context,
    WaterfallSummary summary,
    List<CategorySpendingView> categories,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rincian Pengeluaran Per Prioritas',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Total Pengeluaran & Tabungan: ${MoneyFormatter.formatIdr(summary.totalOutflow)}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                for (final level in [1, 2, 3]) ...[
                  _PriorityBreakdownCard(
                    priority: BudgetPriority.fromLevel(level),
                    tierSummary: switch (level) {
                      1 => summary.p1,
                      2 => summary.p2,
                      _ => summary.p3,
                    },
                    items: categories
                        .where((c) => c.category.priority == level)
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroMiniStat extends StatelessWidget {
  const _HeroMiniStat({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.9),
                ),
          ),
          const SizedBox(height: 2),
          MoneyText(
            amount: amount,
            color: Colors.white,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                ),
          ),
        ],
      ),
    );
  }
}

class _BalanceDetailTile extends StatelessWidget {
  const _BalanceDetailTile({
    required this.title,
    required this.amount,
    required this.color,
    required this.icon,
    required this.onTapDetail,
  });

  final String title;
  final int amount;
  final Color color;
  final IconData icon;
  final VoidCallback onTapDetail;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTapDetail,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            MoneyText(amount: amount, color: color),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'Lihat Rincian',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                Icon(Icons.chevron_right_rounded, size: 16, color: color),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeDueBillRow extends StatelessWidget {
  const _HomeDueBillRow({required this.item});

  final BillInstanceWithTemplate item;

  @override
  Widget build(BuildContext context) {
    final bill = item.instance;
    final dueLocal = bill.dueAt.toLocal();
    final now = DateTime.now();
    final daysLeft = DateTime(dueLocal.year, dueLocal.month, dueLocal.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;

    final (String badge, Color badgeColor) = switch (daysLeft) {
      < 0 => ('Lewat ${daysLeft.abs()} hari', AppColors.overTerracotta),
      0 => ('Jatuh tempo hari ini', AppColors.overTerracotta),
      1 => ('Besok', AppColors.warningAmber),
      _ => ('$daysLeft hari lagi', AppColors.priority2),
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: badgeColor.withValues(alpha: 0.22)),
      ),
      child: Row(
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
                        style: Theme.of(context).textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (item.isInstallment) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.sunnyGoldSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Cicilan',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: AppColors.warningAmber,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '$badge • ${DateFormat('dd MMM yyyy', 'id_ID').format(dueLocal)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: badgeColor,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                amount: bill.estimatedAmount,
                color: badgeColor,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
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
        ],
      ),
    );
  }
}

class _HomeRecentTxRow extends StatelessWidget {
  const _HomeRecentTxRow({required this.item});

  final TransactionWithCategory item;

  @override
  Widget build(BuildContext context) {
    final tx = item.transaction;
    final hasReceipt =
        tx.receiptPath != null && tx.receiptPath!.trim().isNotEmpty;

    final (Color color, int signedAmt, bool signed) = switch (tx.txType) {
      'INCOME' => (AppColors.safeGreen, tx.amount, true),
      'TRANSFER' => (AppColors.skyBlue, tx.amount, false),
      'SAVING_IN' => (AppColors.sunnyGold, tx.amount, false),
      'INVEST_IN' => (AppColors.skyBlue, tx.amount, false),
      _ => (AppColors.overTerracotta, -tx.amount, true),
    };

    final label = tx.note.isNotEmpty
        ? tx.note
        : (item.category?.name ??
            switch (tx.txType) {
              'INCOME' => 'Pemasukan',
              'TRANSFER' => 'Pindah Dana',
              'SAVING_IN' => 'Setor Tabungan',
              'INVEST_IN' => 'Alokasi Investasi',
              _ => 'Pengeluaran',
            });

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  [
                    DateFormat('dd MMM • HH:mm', 'id_ID')
                        .format(tx.occurredAt.toLocal()),
                    item.category?.name ??
                        (tx.txType == 'INCOME' ? 'Pemasukan' : 'Umum'),
                    if (item.account != null) item.account!.name,
                  ].join(' • '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (hasReceipt)
            IconButton(
              icon: const Icon(
                Icons.receipt_long_rounded,
                size: 18,
                color: AppColors.primarySage,
              ),
              tooltip: 'Lihat Struk',
              visualDensity: VisualDensity.compact,
              onPressed: () => ReceiptHelper.showReceiptPreviewDialog(
                context,
                tx.receiptPath!,
                title: 'Struk • $label',
              ),
            ),
          MoneyText(
            amount: signedAmt,
            signed: signed,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _PriorityBreakdownCard extends StatelessWidget {
  const _PriorityBreakdownCard({
    required this.priority,
    required this.tierSummary,
    required this.items,
  });

  final BudgetPriority priority;
  final PriorityTierSummary tierSummary;
  final List<CategorySpendingView> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: priority.color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: priority.color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              PriorityBadge(priority: priority),
              MoneyText(
                amount: tierSummary.totalRealized,
                color: priority.color,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Text(
              'Tidak ada kategori pada prioritas ini.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        item.savedInPeriod > 0
                            ? '${item.category.name} (Tabungan)'
                            : item.category.name,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    MoneyText(
                      amount: item.totalRealized,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _PriorityRow extends StatelessWidget {
  const _PriorityRow({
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
            Row(
              children: [
                MoneyText(
                  amount: spent,
                  style: Theme.of(context).textTheme.bodySmall,
                  color: limit > 0 && spent > limit
                      ? AppColors.overTerracotta
                      : null,
                ),
                Text(' / ', style: Theme.of(context).textTheme.bodySmall),
                MoneyText(
                  amount: limit,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        BudgetProgressBar(spent: spent, limit: limit),
      ],
    );
  }
}
