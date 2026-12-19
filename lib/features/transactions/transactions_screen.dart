import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/daos/finance_dao.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../budget/funding_account_widgets.dart';
import 'quick_input_sheet.dart';
import 'receipt_helper.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _typeFilter = 'ALL'; // ALL | EXPENSE | INCOME | TRANSFER | SAVING_IN
  String? _accountFilterId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final allAsync = ref.watch(allTransactionsProvider);
    final accounts = ref.watch(fundingAccountsProvider).valueOrNull ?? const [];

    final ledgerIndex =
        ref.watch(accountLedgerIndexProvider).valueOrNull ?? const {};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Semua Transaksi'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline_rounded),
            tooltip: 'Catat Transaksi',
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                builder: (_) => const QuickInputSheet(),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Cari catatan, kategori, atau sumber dana...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              children: [
                _FilterChipItem(
                  label: 'Semua',
                  selected: _typeFilter == 'ALL',
                  onTap: () => setState(() => _typeFilter = 'ALL'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: 'Pengeluaran',
                  selected: _typeFilter == 'EXPENSE',
                  onTap: () => setState(() => _typeFilter = 'EXPENSE'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: 'Pemasukan',
                  selected: _typeFilter == 'INCOME',
                  onTap: () => setState(() => _typeFilter = 'INCOME'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: 'Pindah Dana',
                  selected: _typeFilter == 'TRANSFER',
                  onTap: () => setState(() => _typeFilter = 'TRANSFER'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: 'Setor Tabungan',
                  selected: _typeFilter == 'SAVING_IN',
                  onTap: () => setState(() => _typeFilter = 'SAVING_IN'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: 'Investasi',
                  selected: _typeFilter == 'INVEST_IN',
                  onTap: () => setState(() => _typeFilter = 'INVEST_IN'),
                ),
              ],
            ),
          ),
          if (accounts.isNotEmpty) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                children: [
                  ChoiceChip(
                    label: const Text('Semua Sumber Dana'),
                    selected: _accountFilterId == null,
                    onSelected: (_) => setState(() => _accountFilterId = null),
                  ),
                  for (final acc in accounts) ...[
                    const SizedBox(width: 8),
                    ChoiceChip(
                      avatar: Icon(
                        FundingAccountStyle.typeIcon(acc.accountType),
                        size: 16,
                        color: FundingAccountStyle.typeColor(acc.accountType),
                      ),
                      label: Text(acc.name),
                      selected: _accountFilterId == acc.id,
                      onSelected: (_) => setState(() {
                        _accountFilterId =
                            _accountFilterId == acc.id ? null : acc.id;
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Expanded(
            child: allAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Gagal memuat transaksi: $e')),
              data: (items) {
                final filtered = items.where((item) {
                  final tx = item.transaction;
                  if (_typeFilter != 'ALL' && tx.txType != _typeFilter) {
                    return false;
                  }
                  if (_accountFilterId != null &&
                      tx.accountId != _accountFilterId &&
                      tx.toAccountId != _accountFilterId) {
                    return false;
                  }
                  if (_searchQuery.isNotEmpty) {
                    final note = tx.note.toLowerCase();
                    final cat = (item.category?.name ?? '').toLowerCase();
                    final acc = (item.account?.name ?? '').toLowerCase();
                    final toAcc = (item.toAccount?.name ?? '').toLowerCase();
                    if (!note.contains(_searchQuery) &&
                        !cat.contains(_searchQuery) &&
                        !acc.contains(_searchQuery) &&
                        !toAcc.contains(_searchQuery)) {
                      return false;
                    }
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 48,
                            color: AppColors.primarySage.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Belum ada transaksi yang cocok',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Coba ubah filter atau catat transaksi baru dengan tombol +.',
                            style: textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return _TransactionListCard(
                      item: item,
                      balanceInfo: ledgerIndex[item.transaction.id],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _TransactionListCard extends ConsumerWidget {
  const _TransactionListCard({
    required this.item,
    this.balanceInfo,
  });

  final TransactionWithCategory item;
  final AccountTxBalanceInfo? balanceInfo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final tx = item.transaction;
    final localTime = tx.occurredAt.toLocal();

    final (
      String typeLabel,
      Color amountColor,
      int displayAmount,
      bool signed,
      IconData icon,
    ) = switch (tx.txType) {
      'INCOME' => (
          'Pemasukan',
          AppColors.safeGreen,
          tx.amount,
          true,
          Icons.south_west_rounded,
        ),
      'TRANSFER' => (
          'Pindah Dana',
          AppColors.skyBlue,
          tx.amount,
          false,
          Icons.swap_horiz_rounded,
        ),
      'SAVING_IN' => (
          'Setor Tabungan',
          AppColors.sunnyGold,
          tx.amount,
          false,
          Icons.savings_rounded,
        ),
      'INVEST_IN' => (
          'Alokasi Investasi',
          AppColors.skyBlue,
          tx.amount,
          false,
          Icons.trending_up_rounded,
        ),
      _ => (
          item.category?.name ?? 'Pengeluaran',
          AppColors.overTerracotta,
          -tx.amount,
          true,
          Icons.north_east_rounded,
        ),
    };

    final title = tx.note.isNotEmpty
        ? tx.note
        : (item.category?.name ?? typeLabel);

    final hasReceipt =
        tx.receiptPath != null && tx.receiptPath!.trim().isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: amountColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: amountColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('dd MMM yyyy • HH:mm', 'id_ID')
                            .format(localTime),
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      amount: displayAmount,
                      signed: signed,
                      color: amountColor,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          color: AppColors.primarySage,
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Edit Transaksi',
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
                              builder: (_) => QuickInputSheet(
                                existingTransaction: tx,
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                          color: AppColors.lightTextSecondary,
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Hapus Transaksi',
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Hapus Transaksi?'),
                                content: const Text(
                                  'Saldo sumber dana akan otomatis disesuaikan kembali.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Batal'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('Hapus'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true) {
                              await ref
                                  .read(appDatabaseProvider)
                                  .financeDao
                                  .deleteTransaction(tx.id);
                              unawaited(
                                ref.read(syncServiceProvider).flushOutbox(),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.category != null)
                  PriorityBadge(
                    priority: BudgetPriority.fromLevel(item.category!.priority),
                    compact: true,
                  ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: amountColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    typeLabel,
                    style: textTheme.labelSmall?.copyWith(
                      color: amountColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (item.account != null)
                  _AccountChip(
                    name: tx.txType == 'TRANSFER' && item.toAccount != null
                        ? '${item.account!.name} -> ${item.toAccount!.name}'
                        : item.account!.name,
                    accountType: item.account!.accountType,
                  ),
                if (balanceInfo != null &&
                    (balanceInfo!.beforeAnchor ||
                        balanceInfo!.balanceAfter != null))
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: balanceInfo!.beforeAnchor
                          ? AppColors.lightSurfaceVariant
                          : AppColors.primarySage.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      balanceInfo!.beforeAnchor
                          ? 'Sebelum titik acuan saldo'
                          : 'Saldo setelah: ${MoneyFormatter.formatIdr(balanceInfo!.balanceAfter!)}',
                      style: textTheme.labelSmall?.copyWith(
                        color: balanceInfo!.beforeAnchor
                            ? AppColors.lightTextSecondary
                            : AppColors.primarySage,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (hasReceipt)
                  ActionChip(
                    avatar: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.file(
                        File(tx.receiptPath!),
                        width: 20,
                        height: 20,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.receipt_long_rounded, size: 16),
                      ),
                    ),
                    label: const Text('Lihat Struk'),
                    onPressed: () => ReceiptHelper.showReceiptPreviewDialog(
                      context,
                      tx.receiptPath!,
                      title: 'Struk • $title',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountChip extends StatelessWidget {
  const _AccountChip({required this.name, required this.accountType});

  final String name;
  final String accountType;

  @override
  Widget build(BuildContext context) {
    final color = FundingAccountStyle.typeColor(accountType);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(FundingAccountStyle.typeIcon(accountType), size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            name,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
