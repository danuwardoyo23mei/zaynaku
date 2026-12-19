import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/widgets/date_time_picker_field.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/searchable_dropdown_field.dart';
import '../budget/funding_account_widgets.dart';

abstract final class AssetTypeStyle {
  static const List<String> allTypes = [
    'GOLD',
    'MUTUAL_FUND',
    'DEPOSIT',
    'STOCK',
    'PROPERTY',
    'OTHER',
  ];

  static String label(String type) {
    return switch (type) {
      'GOLD' => 'Emas',
      'MUTUAL_FUND' => 'Reksa Dana',
      'DEPOSIT' => 'Deposito / SBN',
      'STOCK' => 'Saham',
      'PROPERTY' => 'Properti / Kendaraan',
      _ => 'Aset Lainnya',
    };
  }

  static IconData icon(String type) {
    return switch (type) {
      'GOLD' => Icons.workspace_premium_rounded,
      'MUTUAL_FUND' => Icons.pie_chart_rounded,
      'DEPOSIT' => Icons.savings_rounded,
      'STOCK' => Icons.trending_up_rounded,
      'PROPERTY' => Icons.home_work_rounded,
      _ => Icons.diamond_outlined,
    };
  }

  static Color color(String type) {
    return switch (type) {
      'GOLD' => AppColors.sunnyGold,
      'MUTUAL_FUND' => AppColors.safeGreen,
      'DEPOSIT' => AppColors.skyBlue,
      'STOCK' => AppColors.funPurple,
      'PROPERTY' => AppColors.funCoral,
      _ => AppColors.primarySage,
    };
  }
}

class AssetsScreen extends ConsumerStatefulWidget {
  const AssetsScreen({super.key});

  @override
  ConsumerState<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends ConsumerState<AssetsScreen> {
  String _typeFilter = 'ALL';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final netWorth = ref.watch(netWorthSummaryProvider);
    final assetsAsync = ref.watch(assetHoldingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pantau Aset & Investasi'),
        actions: [
          if (householdId != null)
            IconButton(
              icon: const Icon(Icons.add_circle_outline_rounded),
              tooltip: 'Tambah Aset / Investasi',
              onPressed: () => _showAssetSheet(context, householdId),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          // 1. Net Worth Hero Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF2563EB),
                  Color(0xFF3B82F6),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: AppColors.skyBlue.withValues(alpha: 0.24),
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
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Kekayaan Bersih Keluarga',
                        style: textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.trending_up_rounded,
                      color: AppColors.sunnyGoldSoft,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                MoneyText(
                  amount: netWorth.netWorth,
                  style: textTheme.headlineMedium?.copyWith(
                    fontSize: 28,
                    color: Colors.white,
                  ),
                  color: Colors.white,
                ),
                const SizedBox(height: 4),
                Text(
                  'Kas & Bank + Aset & Investasi − Sisa Hutang Cicilan',
                  style: textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _NetWorthChip(
                        label: 'Kantong Dana',
                        amount: netWorth.totalLiquidFunds,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _NetWorthChip(
                        label: 'Aset & Investasi',
                        amount: netWorth.totalAssetsValue,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _NetWorthChip(
                        label: 'Sisa Cicilan',
                        amount: -netWorth.totalInstallmentDebt,
                      ),
                    ),
                  ],
                ),
                if (netWorth.totalAssetsCost > 0 ||
                    netWorth.totalAssetsValue > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Selisih Nilai Portofolio',
                          style: textTheme.bodySmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${MoneyFormatter.formatSignedIdr(netWorth.totalInvestmentGain)} (${netWorth.gainPercent >= 0 ? "+" : ""}${netWorth.gainPercent.toStringAsFixed(1)}%)',
                          style: textTheme.labelMedium?.copyWith(
                            color: netWorth.totalInvestmentGain >= 0
                                ? AppColors.sunnyGoldSoft
                                : const Color(0xFFFFD5D5),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Type Filters
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  label: const Text('Semua'),
                  selected: _typeFilter == 'ALL',
                  onSelected: (_) => setState(() => _typeFilter = 'ALL'),
                ),
                for (final t in AssetTypeStyle.allTypes) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    avatar: Icon(
                      AssetTypeStyle.icon(t),
                      size: 16,
                      color: AssetTypeStyle.color(t),
                    ),
                    label: Text(AssetTypeStyle.label(t)),
                    selected: _typeFilter == t,
                    onSelected: (_) => setState(() => _typeFilter = t),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. Asset Holdings List
          assetsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('Gagal memuat daftar aset: $e'),
            data: (assets) {
              final filtered = _typeFilter == 'ALL'
                  ? assets
                  : assets.where((a) => a.assetType == _typeFilter).toList();

              if (filtered.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.diamond_outlined,
                          color: AppColors.sunnyGold,
                          size: 32,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Belum Ada Aset / Investasi Tercatat',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Catat emas, reksa dana, deposito, saham, atau aset keluarga lainnya agar kekayaan bersih terpantau rapi.',
                          style: textTheme.bodySmall,
                        ),
                        if (householdId != null) ...[
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: () =>
                                _showAssetSheet(context, householdId),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Tambah Aset Pertama'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  for (final asset in filtered) ...[
                    _AssetCard(
                      asset: asset,
                      onEdit: householdId == null
                          ? null
                          : () => _showAssetSheet(
                                context,
                                householdId,
                                existing: asset,
                              ),
                      onContribute: () =>
                          _showContributeDialog(context, asset),
                      onUpdateValue: () =>
                          _showUpdateValuationDialog(context, asset),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showAssetSheet(
    BuildContext context,
    String householdId, {
    AssetHolding? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final qtyCtrl = TextEditingController(text: existing?.quantityLabel ?? '');
    final costCtrl = TextEditingController(
      text: existing != null ? MoneyFormatter.formatDigits(existing.costBasis) : '',
    );
    final valueCtrl = TextEditingController(
      text: existing != null ? MoneyFormatter.formatDigits(existing.currentValue) : '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    var assetType = existing?.assetType ?? 'GOLD';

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
                          ? 'Tambah Aset / Investasi'
                          : 'Edit Aset / Investasi',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    if (existing != null)
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.overTerracotta,
                        ),
                        tooltip: 'Hapus Aset',
                        onPressed: () async {
                          await ref
                              .read(appDatabaseProvider)
                              .financeDao
                              .deleteAssetHolding(existing.id);
                          unawaited(ref.read(syncServiceProvider).flushOutbox());
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: assetType,
                  decoration: const InputDecoration(
                    labelText: 'Jenis Aset / Investasi',
                  ),
                  items: AssetTypeStyle.allTypes
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(AssetTypeStyle.label(t)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => assetType = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Aset (mis. Emas Antam / Bibit RDPU)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: qtyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Jumlah / Satuan (mis. 5 gram / 1.200 unit)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: costCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Modal Beli / Pokok Awal (Rp)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: valueCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Nilai Pasar Saat Ini (Rp)',
                    helperText: 'Kosongkan jika sama dengan modal awal',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan (opsional, mis. Tempat simpan)',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) return;
                    final cost = MoneyFormatter.parseIdr(costCtrl.text);
                    final currentVal = valueCtrl.text.trim().isEmpty
                        ? cost
                        : MoneyFormatter.parseIdr(valueCtrl.text);

                    await ref
                        .read(appDatabaseProvider)
                        .financeDao
                        .upsertAssetHolding(
                          id: existing?.id,
                          householdId: householdId,
                          name: name,
                          assetType: assetType,
                          quantityLabel: qtyCtrl.text.trim(),
                          costBasis: cost,
                          currentValue: currentVal,
                          notes: notesCtrl.text.trim(),
                        );
                    unawaited(ref.read(syncServiceProvider).flushOutbox());
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Simpan Aset'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showContributeDialog(
    BuildContext context,
    AssetHolding asset,
  ) async {
    final amountCtrl = TextEditingController();
    final accounts = ref.read(fundingAccountsProvider).valueOrNull ?? const [];
    String? selectedAccountId =
        accounts.isNotEmpty ? accounts.first.id : null;
    var deductFromAccount = accounts.isNotEmpty;
    var occurredAt = DateTime.now();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Tambah Modal • ${asset.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Nominal Tambahan (Rp)',
                  ),
                ),
                const SizedBox(height: 12),
                DateTimePickerField(
                  label: 'Tanggal & Jam Alokasi',
                  value: occurredAt,
                  onChanged: (dt) {
                    if (dt != null) setDialogState(() => occurredAt = dt);
                  },
                ),
                if (accounts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Ambil dari Kantong Sumber Dana'),
                    value: deductFromAccount,
                    onChanged: (v) =>
                        setDialogState(() => deductFromAccount = v),
                  ),
                  if (deductFromAccount)
                    SearchableDropdownField<String>(
                      label: 'Pilih Sumber Dana',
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
                final amount = MoneyFormatter.parseIdr(amountCtrl.text);
                if (amount <= 0) return;

                await ref
                    .read(appDatabaseProvider)
                    .financeDao
                    .addAssetContribution(
                      assetId: asset.id,
                      amount: amount,
                      sourceAccountId:
                          deductFromAccount ? selectedAccountId : null,
                      occurredAt: occurredAt,
                    );
                unawaited(ref.read(syncServiceProvider).flushOutbox());
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Alokasikan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showUpdateValuationDialog(
    BuildContext context,
    AssetHolding asset,
  ) async {
    final valCtrl = TextEditingController(
      text: MoneyFormatter.formatDigits(asset.currentValue),
    );
    final qtyCtrl = TextEditingController(text: asset.quantityLabel);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update Nilai • ${asset.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: valCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Nilai Pasar Terbaru (Rp)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qtyCtrl,
              decoration: const InputDecoration(
                labelText: 'Jumlah / Satuan Terbaru',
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
              final nextVal = valCtrl.text.trim().isEmpty
                  ? asset.currentValue
                  : MoneyFormatter.parseIdr(valCtrl.text);
              await ref
                  .read(appDatabaseProvider)
                  .financeDao
                  .updateAssetValuation(
                    assetId: asset.id,
                    newCurrentValue: nextVal,
                    newQuantityLabel: qtyCtrl.text.trim(),
                  );
              unawaited(ref.read(syncServiceProvider).flushOutbox());
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Simpan Nilai'),
          ),
        ],
      ),
    );
  }
}

class _NetWorthChip extends StatelessWidget {
  const _NetWorthChip({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.88),
                ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          MoneyText(
            amount: amount,
            color: Colors.white,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 12,
                ),
          ),
        ],
      ),
    );
  }
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({
    required this.asset,
    required this.onEdit,
    required this.onContribute,
    required this.onUpdateValue,
  });

  final AssetHolding asset;
  final VoidCallback? onEdit;
  final VoidCallback onContribute;
  final VoidCallback onUpdateValue;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = AssetTypeStyle.color(asset.assetType);
    final gain = asset.currentValue - asset.costBasis;
    final gainPct =
        asset.costBasis <= 0 ? 0.0 : (gain / asset.costBasis) * 100;
    final gainColor = gain >= 0 ? AppColors.safeGreen : AppColors.overTerracotta;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(AssetTypeStyle.icon(asset.assetType), color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(asset.name, style: textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          [
                            AssetTypeStyle.label(asset.assetType),
                            if (asset.quantityLabel.isNotEmpty)
                              asset.quantityLabel,
                          ].join(' • '),
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      MoneyText(
                        amount: asset.currentValue,
                        color: color,
                      ),
                      Text(
                        '${MoneyFormatter.formatSignedIdr(gain)} (${gainPct >= 0 ? "+" : ""}${gainPct.toStringAsFixed(1)}%)',
                        style: textTheme.labelSmall?.copyWith(
                          color: gainColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Modal Awal: ${MoneyFormatter.formatIdr(asset.costBasis)}',
                    style: textTheme.bodySmall,
                  ),
                  if (asset.notes.isNotEmpty)
                    Flexible(
                      child: Text(
                        asset.notes,
                        style: textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onContribute,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Tambah Modal'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onUpdateValue,
                      icon: const Icon(Icons.edit_calendar_outlined, size: 17),
                      label: const Text('Update Nilai'),
                    ),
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
