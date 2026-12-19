import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/widgets/date_time_picker_field.dart';

abstract final class FundingAccountStyle {
  static String typeLabel(String accountType) {
    return switch (accountType) {
      'BANK' => 'Rekening',
      'EWALLET' => 'E-Wallet',
      _ => 'Tunai',
    };
  }

  static IconData typeIcon(String accountType) {
    return switch (accountType) {
      'BANK' => Icons.account_balance_rounded,
      'EWALLET' => Icons.smartphone_rounded,
      _ => Icons.payments_rounded,
    };
  }

  static Color typeColor(String accountType) {
    return switch (accountType) {
      'BANK' => AppColors.bankBlue,
      'EWALLET' => AppColors.ewalletPurple,
      _ => AppColors.cashGreen,
    };
  }
}

Future<void> showFundingAccountSheet(
  BuildContext context,
  WidgetRef ref,
  String householdId, {
  FundingAccount? existing,
}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final purposeCtrl = TextEditingController(text: existing?.purpose ?? '');
  final balanceCtrl = TextEditingController(
    text: existing != null ? MoneyFormatter.formatDigits(existing.balance) : '0',
  );
  var accountType = existing?.accountType ?? 'CASH';
  DateTime? balanceAsOf = existing?.balanceAsOf?.toLocal();
  var didChangeBalanceAsOf = false;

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
                    existing == null ? 'Tambah Kantong Dana' : 'Edit Kantong Dana',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  if (existing != null)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.overTerracotta,
                      ),
                      tooltip: 'Hapus Kantong Dana',
                      onPressed: () async {
                        await ref
                            .read(appDatabaseProvider)
                            .financeDao
                            .deleteFundingAccount(existing.id);
                        unawaited(ref.read(syncServiceProvider).flushOutbox());
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'CASH',
                    icon: Icon(Icons.payments_outlined, size: 18),
                    label: Text('Tunai'),
                  ),
                  ButtonSegment(
                    value: 'EWALLET',
                    icon: Icon(Icons.smartphone_outlined, size: 18),
                    label: Text('E-Wallet'),
                  ),
                  ButtonSegment(
                    value: 'BANK',
                    icon: Icon(Icons.account_balance_outlined, size: 18),
                    label: Text('Rekening'),
                  ),
                ],
                selected: {accountType},
                onSelectionChanged: (s) =>
                    setModalState(() => accountType = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: switch (accountType) {
                    'BANK' => 'Nama Rekening (mis. BCA Keluarga / Mandiri)',
                    'EWALLET' => 'Nama E-Wallet (mis. GoPay / Dana / OVO)',
                    _ => 'Nama Dompet Tunai (mis. Dompet Ayah / Kas Rumah)',
                  },
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: purposeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Peruntukan (mis. Belanja dapur / Tagihan rutin)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: balanceCtrl,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                inputFormatters: [
                  ThousandsSeparatorInputFormatter(allowNegative: true),
                ],
                decoration: const InputDecoration(
                  labelText: 'Saldo Saat Ini (Rp)',
                  helperText: 'Otomatis bertambah saat pemasukan & berkurang saat pengeluaran',
                ),
              ),
              const SizedBox(height: 12),
              DateTimePickerField(
                label: 'Saldo Berlaku Per Tanggal & Jam',
                value: balanceAsOf,
                allowClear: true,
                emptyText: 'Otomatis (saat disimpan / seluruh riwayat)',
                helperText:
                    'Transaksi sebelum titik acuan waktu ini tidak mengubah saldo di atas.',
                onChanged: (dt) {
                  setModalState(() {
                    balanceAsOf = dt;
                    didChangeBalanceAsOf = true;
                  });
                },
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) return;
                  final balance = MoneyFormatter.parseIdr(
                    balanceCtrl.text,
                    allowNegative: true,
                  );
                  await ref
                      .read(appDatabaseProvider)
                      .financeDao
                      .upsertFundingAccount(
                        id: existing?.id,
                        householdId: householdId,
                        name: name,
                        accountType: accountType,
                        purpose: purposeCtrl.text.trim(),
                        balance: balance,
                        balanceAsOf: balanceAsOf,
                        clearBalanceAsOf:
                            didChangeBalanceAsOf && balanceAsOf == null,
                      );
                  unawaited(ref.read(syncServiceProvider).flushOutbox());
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Simpan Kantong Dana'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
