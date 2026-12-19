import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/widgets/date_time_picker_field.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/searchable_dropdown_field.dart';
import '../budget/funding_account_widgets.dart';
import 'receipt_helper.dart';

/// Ergonomic Quick Input bottom sheet supporting Funding Accounts, Receipt Photos,
/// Expenses, Income, Transfers, and Saving Fund deposits.
class QuickInputSheet extends ConsumerStatefulWidget {
  const QuickInputSheet({
    super.key,
    this.existingTransaction,
    this.billInstanceId,
    this.initialAmount = 0,
    this.initialCategoryId,
    this.initialNote = '',
    this.initialTxType = 'EXPENSE',
  });

  final Transaction? existingTransaction;
  final String? billInstanceId;
  final int initialAmount;
  final String? initialCategoryId;
  final String initialNote;
  final String initialTxType;

  @override
  ConsumerState<QuickInputSheet> createState() => _QuickInputSheetState();
}

class _QuickInputSheetState extends ConsumerState<QuickInputSheet> {
  late int _amount;
  late final TextEditingController _noteController;
  late String _txType;
  late DateTime _occurredAt;
  String? _selectedCategoryId;
  String? _selectedAccountId;
  String? _selectedToAccountId;
  String? _receiptPath;
  bool _deductAccountOnSaving = true;
  bool _deductAccountOnExpense = true;
  bool _didAutoDetectBillTxType = false;
  bool _saving = false;

  bool get _isEditing => widget.existingTransaction != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingTransaction;
    if (existing != null) {
      _amount = existing.amount;
      _txType = existing.txType;
      _occurredAt = existing.occurredAt.toLocal();
      _selectedCategoryId = existing.categoryId;
      _selectedAccountId = existing.accountId;
      _selectedToAccountId = existing.toAccountId;
      _receiptPath = existing.receiptPath;
      _noteController = TextEditingController(text: existing.note);
      if (existing.txType == 'SAVING_IN') {
        _deductAccountOnSaving = existing.accountId != null;
      } else if (existing.txType == 'EXPENSE') {
        _deductAccountOnExpense = existing.accountId != null;
      }
    } else {
      _amount = widget.initialAmount;
      _selectedCategoryId = widget.initialCategoryId;
      _noteController = TextEditingController(text: widget.initialNote);
      _txType = widget.initialTxType;
      _occurredAt = DateTime.now();
      if (widget.initialNote.startsWith('Pakai ')) {
        _deductAccountOnExpense = false;
      }
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _appendDigit(String digit) {
    HapticFeedback.selectionClick();
    final nextText = '${_amount == 0 ? '' : _amount}$digit';
    if (nextText.length > 11) return;
    setState(() {
      _amount = int.tryParse(nextText) ?? _amount;
    });
  }

  void _addPreset(int value) {
    HapticFeedback.lightImpact();
    setState(() {
      _amount += value;
    });
  }

  void _backspace() {
    HapticFeedback.selectionClick();
    setState(() {
      _amount = _amount ~/ 10;
    });
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final path = await ReceiptHelper.pickAndPersistReceiptImage(source);
      if (path != null && mounted) {
        setState(() => _receiptPath = path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengambil foto struk: $e')),
        );
      }
    }
  }

  Future<void> _saveTransaction(String householdId) async {
    if (_amount <= 0 || _saving) return;
    if (_txType == 'TRANSFER' &&
        (_selectedAccountId == null ||
            _selectedToAccountId == null ||
            _selectedAccountId == _selectedToAccountId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih sumber dana asal dan tujuan yang berbeda.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      final db = ref.read(appDatabaseProvider);
      final categories =
          ref.read(categorySpendingProvider).valueOrNull ?? const [];
      final isSelectedSavingFund = _txType == 'EXPENSE' &&
          categories.any(
            (c) =>
                c.category.id == _selectedCategoryId &&
                c.category.categoryKind == 'SAVING_FUND',
          );
      final effectiveAccountId = switch (_txType) {
        'SAVING_IN' => _deductAccountOnSaving ? _selectedAccountId : null,
        'EXPENSE' =>
          (isSelectedSavingFund && !_deductAccountOnExpense)
              ? null
              : _selectedAccountId,
        _ => _selectedAccountId,
      };
      if (_isEditing) {
        final existing = widget.existingTransaction!;
        await db.financeDao.updateTransaction(
          txId: existing.id,
          amount: _amount,
          categoryId: (_txType == 'EXPENSE' || _txType == 'SAVING_IN')
              ? _selectedCategoryId
              : null,
          accountId: effectiveAccountId,
          toAccountId: _txType == 'TRANSFER' ? _selectedToAccountId : null,
          deductFromAccountOnSaving: _deductAccountOnSaving,
          note: _noteController.text,
          occurredAt: _occurredAt,
        );
      } else {
        await db.financeDao.addTransaction(
          householdId: householdId,
          txType: _txType,
          amount: _amount,
          categoryId: (_txType == 'EXPENSE' || _txType == 'SAVING_IN')
              ? _selectedCategoryId
              : null,
          accountId: effectiveAccountId,
          toAccountId: _txType == 'TRANSFER' ? _selectedToAccountId : null,
          billInstanceId: widget.billInstanceId,
          receiptPath: _txType == 'EXPENSE' ? _receiptPath : null,
          deductFromAccountOnSaving: _deductAccountOnSaving,
          note: _noteController.text,
          occurredAt: _occurredAt,
        );
      }

      final billId = widget.billInstanceId;
      if (!_isEditing && billId != null && billId.isNotEmpty) {
        final notif = ref.read(notificationServiceProvider);
        await notif.cancelBillNotification(billId);
        final nextInstance =
            await db.billDao.ensureNextRecurringInstance(billId);
        if (nextInstance != null) {
          await notif.scheduleBillNotification(nextInstance);
        }
      }

      unawaited(ref.read(syncServiceProvider).flushOutbox());
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recordNihilToday() async {
    await ref.read(appDatabaseProvider).financeDao.recordNihilSpendingToday();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Mantap! Hari ini dicatat nihil pengeluaran, streak tetap terjaga.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final categories =
        ref.watch(categorySpendingProvider).valueOrNull ?? const [];
    final accounts = ref.watch(fundingAccountsProvider).valueOrNull ?? const [];

    final savingCategories = categories
        .where((c) => c.category.categoryKind == 'SAVING_FUND')
        .toList();

    // Auto-switch bill payments tied to a SAVING_FUND category into SAVING_IN
    // so paying from Tagihan directly updates Monitor Dana Tabungan & Tujuan.
    if (widget.billInstanceId != null &&
        !_didAutoDetectBillTxType &&
        categories.isNotEmpty) {
      _didAutoDetectBillTxType = true;
      final isSavingBill = savingCategories.any(
        (c) => c.category.id == _selectedCategoryId,
      );
      if (isSavingBill && _txType != 'SAVING_IN') {
        _txType = 'SAVING_IN';
        _deductAccountOnSaving = true;
      }
    }

    final selectableCategories =
        _txType == 'SAVING_IN' && savingCategories.isNotEmpty
            ? savingCategories
            : categories;

    if ((_selectedCategoryId == null ||
            !selectableCategories
                .any((c) => c.category.id == _selectedCategoryId)) &&
        selectableCategories.isNotEmpty) {
      _selectedCategoryId = selectableCategories.first.category.id;
    }

    if ((_selectedAccountId == null ||
            !accounts.any((a) => a.id == _selectedAccountId)) &&
        accounts.isNotEmpty) {
      _selectedAccountId = accounts.first.id;
    }
    if ((_selectedToAccountId == null ||
            !accounts.any((a) => a.id == _selectedToAccountId)) &&
        accounts.length > 1) {
      _selectedToAccountId = accounts[1].id;
    }

    final isSelectedSavingFundOnExpense = _txType == 'EXPENSE' &&
        savingCategories.any((c) => c.category.id == _selectedCategoryId);
    final showAccountDropdown = switch (_txType) {
      'SAVING_IN' => _deductAccountOnSaving,
      'EXPENSE' => !isSelectedSavingFundOnExpense || _deductAccountOnExpense,
      _ => true,
    };

    final amountColor = switch (_txType) {
      'INCOME' => AppColors.safeGreen,
      'TRANSFER' => AppColors.skyBlue,
      'SAVING_IN' => AppColors.sunnyGold,
      _ => AppColors.overTerracotta,
    };

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).dividerColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (widget.billInstanceId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySage.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.receipt_long_rounded,
                          size: 18,
                          color: AppColors.primarySage,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _txType == 'SAVING_IN'
                                ? 'Setoran Tabungan/Tujuan • Terhubung ke Monitor Dana Tabungan'
                                : 'Pembayaran Tagihan • Pilih sumber dana pembayarannya',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.primarySage,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_isEditing && _txType == 'INVEST_IN')
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.skyBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Edit Transaksi Alokasi Investasi',
                      style: textTheme.titleSmall?.copyWith(
                        color: AppColors.skyBlue,
                      ),
                    ),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'EXPENSE',
                            label: Text('Keluar'),
                          ),
                          ButtonSegment(
                            value: 'INCOME',
                            label: Text('Masuk'),
                          ),
                          ButtonSegment(
                            value: 'TRANSFER',
                            label: Text('Pindah'),
                          ),
                          ButtonSegment(
                            value: 'SAVING_IN',
                            label: Text('Tabung'),
                          ),
                        ],
                        selected: {_txType},
                        onSelectionChanged:
                            (widget.billInstanceId != null || _isEditing)
                                ? null
                                : (selection) {
                                    setState(() => _txType = selection.first);
                                  },
                      ),
                      if (widget.billInstanceId == null && !_isEditing) ...[
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: _recordNihilToday,
                          child: const Text('Nihil'),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Center(
                child: MoneyText(
                  amount: _amount,
                  style: textTheme.headlineMedium?.copyWith(fontSize: 32),
                  color: amountColor,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _PresetChip(label: '+10rb', onTap: () => _addPreset(10000)),
                  const SizedBox(width: 8),
                  _PresetChip(label: '+50rb', onTap: () => _addPreset(50000)),
                  const SizedBox(width: 8),
                  _PresetChip(label: '+100rb', onTap: () => _addPreset(100000)),
                ],
              ),

              // Funding Account Selector (Type-to-filter Dropdown)
              if (accounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      switch (_txType) {
                        'INCOME' => 'Masuk ke Sumber Dana',
                        'TRANSFER' => 'Dari Sumber Dana',
                        'SAVING_IN' => 'Ambil dari Sumber Dana (opsional)',
                        _ => 'Bayar dari Sumber Dana',
                      },
                      style: textTheme.labelMedium,
                    ),
                    if (householdId != null)
                      GestureDetector(
                        onTap: () => showFundingAccountSheet(
                          context,
                          ref,
                          householdId,
                        ),
                        child: Text(
                          '+ Kelola',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.primarySage,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_txType == 'SAVING_IN')
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Potong saldo sumber dana'),
                    subtitle: const Text(
                      'Dana dipindahkan keluar dari saldo kantong menuju pos tabungan',
                    ),
                    value: _deductAccountOnSaving,
                    onChanged: (v) => setState(() => _deductAccountOnSaving = v),
                  ),
                if (isSelectedSavingFundOnExpense)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Potong saldo kantong dana'),
                    subtitle: Text(
                      _deductAccountOnExpense
                          ? 'Mengurangi kantong dana langsung'
                          : 'Memakai saldo dana tabungan yang sudah disisihkan sebelumnya',
                    ),
                    value: _deductAccountOnExpense,
                    onChanged: (v) =>
                        setState(() => _deductAccountOnExpense = v),
                  ),
                if (showAccountDropdown) ...[
                  const SizedBox(height: 6),
                  SearchableDropdownField<String>(
                    label: switch (_txType) {
                      'INCOME' => 'Sumber Dana Tujuan',
                      'TRANSFER' => 'Dari Sumber Dana',
                      'SAVING_IN' => 'Potong dari Sumber Dana',
                      _ => 'Sumber Dana Pembayaran',
                    },
                    hintText: 'Ketik nama bank / dompet...',
                    selectedValue: _selectedAccountId,
                    options: accounts.map((acc) {
                      final color =
                          FundingAccountStyle.typeColor(acc.accountType);
                      return SearchableDropdownOption<String>(
                        value: acc.id,
                        label:
                            '${acc.name} (${MoneyFormatter.formatIdr(acc.balance)})',
                        subtitle: [
                          FundingAccountStyle.typeLabel(acc.accountType),
                          if (acc.purpose.isNotEmpty) acc.purpose,
                        ].join(' • '),
                        leading: Icon(
                          FundingAccountStyle.typeIcon(acc.accountType),
                          size: 18,
                          color: color,
                        ),
                        searchTerms:
                            '${acc.name} ${FundingAccountStyle.typeLabel(acc.accountType)} ${acc.purpose}',
                      );
                    }).toList(),
                    onChanged: (v) => setState(() => _selectedAccountId = v),
                  ),
                ],
                if (_txType == 'TRANSFER') ...[
                  const SizedBox(height: 10),
                  SearchableDropdownField<String>(
                    label: 'Pindah ke Sumber Dana',
                    hintText: 'Ketik tujuan pindah dana...',
                    selectedValue: _selectedToAccountId,
                    options: accounts.map((acc) {
                      final color =
                          FundingAccountStyle.typeColor(acc.accountType);
                      return SearchableDropdownOption<String>(
                        value: acc.id,
                        label:
                            '${acc.name} (${MoneyFormatter.formatIdr(acc.balance)})',
                        subtitle:
                            FundingAccountStyle.typeLabel(acc.accountType),
                        leading: Icon(
                          FundingAccountStyle.typeIcon(acc.accountType),
                          size: 18,
                          color: color,
                        ),
                        searchTerms:
                            '${acc.name} ${FundingAccountStyle.typeLabel(acc.accountType)} ${acc.purpose}',
                      );
                    }).toList(),
                    onChanged: (v) => setState(() => _selectedToAccountId = v),
                  ),
                ],
              ],

              // Budget Category / Saving Fund Selector (Type-to-filter Dropdown)
              if ((_txType == 'EXPENSE' || _txType == 'SAVING_IN') &&
                  selectableCategories.isNotEmpty) ...[
                const SizedBox(height: 10),
                SearchableDropdownField<String>(
                  label: _txType == 'SAVING_IN'
                      ? 'Tujuan Dana Tabungan'
                      : 'Pos Anggaran',
                  hintText: 'Ketik nama pos anggaran...',
                  selectedValue: _selectedCategoryId,
                  options: selectableCategories.map((item) {
                    final cat = item.category;
                    final tier = BudgetPriority.fromLevel(cat.priority);
                    final kindLabel = switch (cat.categoryKind) {
                      'SAVING_FUND' => 'Tabungan',
                      'INSTALLMENT' => 'Cicilan',
                      _ => 'Rutin',
                    };
                    return SearchableDropdownOption<String>(
                      value: cat.id,
                      label: 'P${tier.level} • ${cat.name}',
                      subtitle:
                          '$kindLabel • Rencana ${MoneyFormatter.formatIdr(cat.monthlyLimit)}/bln',
                      leading: PriorityBadge(priority: tier, compact: true),
                      searchTerms: '${cat.name} P${tier.level} $kindLabel',
                    );
                  }).toList(),
                  onChanged: (v) => setState(() => _selectedCategoryId = v),
                ),
              ],

              const SizedBox(height: 10),
              DateTimePickerField(
                label: 'Tanggal & Jam Transaksi',
                value: _occurredAt,
                onChanged: (dt) {
                  if (dt != null) setState(() => _occurredAt = dt);
                },
              ),

              const SizedBox(height: 10),
              TextField(
                controller: _noteController,
                style: textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: switch (_txType) {
                    'INCOME' => 'Sumber pemasukan (mis. Freelance desain)...',
                    'TRANSFER' => 'Keterangan pindah dana (mis. Tarik tunai ATM)...',
                    'SAVING_IN' => 'Catatan setoran tabungan...',
                    _ => 'Catatan singkat (mis. Belanja sayur)...',
                  },
                  isDense: true,
                ),
              ),

              // Receipt Photo Attachment (EXPENSE)
              if (_txType == 'EXPENSE') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickReceipt(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: const Text('Foto Struk'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickReceipt(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('Dari Galeri'),
                      ),
                    ),
                  ],
                ),
                if (_receiptPath != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.lightSurfaceVariant,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.lightBorder),
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => ReceiptHelper.showReceiptPreviewDialog(
                            context,
                            _receiptPath!,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              File(_receiptPath!),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Foto struk terlampir (ketuk untuk perbesar)',
                            style: textTheme.bodySmall,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() => _receiptPath = null),
                        ),
                      ],
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 10),
              _NumericPad(
                onDigit: _appendDigit,
                onBackspace: _backspace,
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: (_amount > 0 && householdId != null && !_saving)
                    ? () => _saveTransaction(householdId)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    _isEditing
                        ? 'Simpan Perubahan'
                        : (widget.billInstanceId != null
                            ? 'Konfirmasi Bayar Tagihan'
                            : 'Simpan Transaksi'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _NumericPad extends StatelessWidget {
  const _NumericPad({
    required this.onDigit,
    required this.onBackspace,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    const keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['000', '0', 'BACK'],
    ];

    return Column(
      children: keys
          .map(
            (row) => Row(
              children: row.map((key) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: OutlinedButton(
                      onPressed: () {
                        if (key == 'BACK') {
                          onBackspace();
                        } else {
                          onDigit(key);
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: key == 'BACK'
                          ? const Icon(Icons.backspace_outlined, size: 18)
                          : Text(
                              key,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                    ),
                  ),
                );
              }).toList(),
            ),
          )
          .toList(),
    );
  }
}
