import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/priority_badge.dart';

/// Ergonomic < 5 second Quick Input bottom sheet wired to SQLite & Sync Outbox.
class QuickInputSheet extends ConsumerStatefulWidget {
  const QuickInputSheet({
    super.key,
    this.billInstanceId,
    this.initialAmount = 0,
    this.initialCategoryId,
    this.initialNote = '',
  });

  final String? billInstanceId;
  final int initialAmount;
  final String? initialCategoryId;
  final String initialNote;

  @override
  ConsumerState<QuickInputSheet> createState() => _QuickInputSheetState();
}

class _QuickInputSheetState extends ConsumerState<QuickInputSheet> {
  late int _amount;
  late final TextEditingController _noteController;
  String _txType = 'EXPENSE';
  String? _selectedCategoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amount = widget.initialAmount;
    _selectedCategoryId = widget.initialCategoryId;
    _noteController = TextEditingController(text: widget.initialNote);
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

  Future<void> _saveTransaction(String householdId) async {
    if (_amount <= 0 || _saving) return;
    setState(() => _saving = true);

    try {
      final db = ref.read(appDatabaseProvider);
      await db.financeDao.addTransaction(
        householdId: householdId,
        txType: _txType,
        amount: _amount,
        categoryId: _txType == 'EXPENSE' ? _selectedCategoryId : null,
        billInstanceId: widget.billInstanceId,
        note: _noteController.text,
      );

      final billId = widget.billInstanceId;
      if (billId != null && billId.isNotEmpty) {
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

    if (_selectedCategoryId == null && categories.isNotEmpty) {
      _selectedCategoryId = categories.first.category.id;
    }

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
                            'Pembayaran Tagihan • Nominal & kategori sudah diisi otomatis',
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
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'EXPENSE',
                          label: Text('Pengeluaran'),
                        ),
                        ButtonSegment(
                          value: 'INCOME',
                          label: Text('Pemasukan'),
                        ),
                      ],
                      selected: {_txType},
                      onSelectionChanged: widget.billInstanceId != null
                          ? null
                          : (selection) {
                              setState(() => _txType = selection.first);
                            },
                    ),
                  ),
                  if (widget.billInstanceId == null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _recordNihilToday,
                      child: const Text('Nihil Hari Ini'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: MoneyText(
                  amount: _amount,
                  style: textTheme.headlineMedium?.copyWith(fontSize: 32),
                  color: _txType == 'EXPENSE'
                      ? AppColors.overTerracotta
                      : AppColors.safeGreen,
                ),
              ),
              const SizedBox(height: 10),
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
              if (_txType == 'EXPENSE' && categories.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, index) {
                      final cat = categories[index].category;
                      final selected = cat.id == _selectedCategoryId;
                      final tier = BudgetPriority.fromLevel(cat.priority);
                      return ChoiceChip(
                        selected: selected,
                        label: Text('P${tier.level} • ${cat.name}'),
                        selectedColor: tier.color.withValues(alpha: 0.18),
                        onSelected: (_) =>
                            setState(() => _selectedCategoryId = cat.id),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  hintText: _txType == 'EXPENSE'
                      ? 'Catatan singkat (mis. Belanja sayur)...'
                      : 'Sumber pemasukan (mis. Freelance desain)...',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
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
                    widget.billInstanceId != null
                        ? 'Konfirmasi Bayar Tagihan'
                        : 'Simpan Transaksi',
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
