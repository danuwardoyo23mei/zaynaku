import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/period_helper.dart';
import '../../core/widgets/budget_progress_bar.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/sync_status_chip.dart';
import '../auth_household/household_settings_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final household = ref.watch(activeHouseholdProvider).valueOrNull;
    final periodMonth = ref.watch(currentPeriodMonthProvider);
    final summary = ref.watch(waterfallSummaryProvider);
    final (syncState, pendingCount) = ref.watch(syncVisualStateProvider);
    final recentTxs = ref.watch(recentTransactionsProvider).valueOrNull ?? const [];
    final achievements = ref.watch(achievementEvaluationsProvider);
    final weeklyStreak = achievements.first;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(household?.name ?? 'Zaynaku', style: textTheme.titleLarge),
            Text(
              PeriodHelper.formatPeriodLabel(periodMonth),
              style: textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          SyncStatusChip(
            state: syncState,
            pendingCount: pendingCount,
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          // Safe-to-Spend Summary Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sisa Saldo Aman Bulan Ini', style: textTheme.bodySmall),
                  const SizedBox(height: 6),
                  MoneyText(
                    amount: summary.safeToSpend,
                    style: textTheme.headlineMedium,
                    color: summary.safeToSpend >= 0
                        ? AppColors.primarySage
                        : AppColors.overTerracotta,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _MiniStat(
                          label: 'Pemasukan Pasti',
                          amount: summary.fixedReceived,
                          color: AppColors.safeGreen,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _MiniStat(
                          label: 'Tambahan Masuk',
                          amount: summary.variableReceived,
                          color: AppColors.priority2,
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
                          style: textTheme.bodySmall,
                        ),
                        MoneyText(
                          amount: summary.totalEstimatedPending,
                          style: textTheme.bodySmall,
                          color: AppColors.warningAmber,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Priority Health Overview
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
                    spent: summary.p1.spent,
                    limit: summary.p1.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _PriorityRow(
                    priority: BudgetPriority.p2,
                    spent: summary.p2.spent,
                    limit: summary.p2.budgetLimit,
                  ),
                  const SizedBox(height: 12),
                  _PriorityRow(
                    priority: BudgetPriority.p3,
                    spent: summary.p3.spent,
                    limit: summary.p3.budgetLimit,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Weekly Achievement Streak Card
          Card(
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
                              : AppColors.primarySage)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      weeklyStreak.isAchieved
                          ? Icons.verified_rounded
                          : Icons.emoji_events_outlined,
                      color: AppColors.primarySage,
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
                  TextButton(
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

          // Recent Transactions
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Transaksi Terbaru', style: textTheme.titleMedium),
                  const SizedBox(height: 10),
                  if (recentTxs.isEmpty)
                    Text(
                      'Belum ada catatan transaksi. Tekan tombol + di bawah untuk mencatat dalam < 5 detik.',
                      style: textTheme.bodySmall,
                    )
                  else
                    for (final item in recentTxs.take(5))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.transaction.note.isNotEmpty
                                        ? item.transaction.note
                                        : (item.category?.name ?? 'Transaksi'),
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    item.category?.name ??
                                        (item.transaction.txType == 'INCOME'
                                            ? 'Pemasukan'
                                            : 'Umum'),
                                    style: textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            MoneyText(
                              amount: item.transaction.txType == 'INCOME'
                                  ? item.transaction.amount
                                  : -item.transaction.amount,
                              signed: true,
                              color: item.transaction.txType == 'INCOME'
                                  ? AppColors.safeGreen
                                  : AppColors.overTerracotta,
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          MoneyText(amount: amount, color: color),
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
