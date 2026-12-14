import '../../../core/database/app_database.dart';
import '../../../core/database/daos/bill_dao.dart';

class NetWorthSummary {
  const NetWorthSummary({
    required this.totalLiquidFunds,
    required this.totalAssetsValue,
    required this.totalAssetsCost,
    required this.totalInstallmentDebt,
  });

  /// Total balance across Tunai, E-Wallet, and Rekening Bank.
  final int totalLiquidFunds;

  /// Current market value across all active AssetHoldings.
  final int totalAssetsValue;

  /// Cost basis across all active AssetHoldings.
  final int totalAssetsCost;

  /// Total remaining amount to pay off (Nominal Lunas - Terbayar) across active cicilan.
  final int totalInstallmentDebt;

  int get totalInvestmentGain => totalAssetsValue - totalAssetsCost;
  double get gainPercent =>
      totalAssetsCost <= 0 ? 0.0 : (totalInvestmentGain / totalAssetsCost) * 100;
  int get grossWealth => totalLiquidFunds + totalAssetsValue;
  int get netWorth => grossWealth - totalInstallmentDebt;
}

abstract final class NetWorthCalculator {
  static NetWorthSummary compute({
    required List<FundingAccount> accounts,
    required List<AssetHolding> assets,
    required List<BillInstanceWithTemplate> bills,
  }) {
    final totalLiquid = accounts
        .where((a) => a.deletedAt == null && a.isActive)
        .fold<int>(0, (sum, a) => sum + a.balance);

    var totalAssetsValue = 0;
    var totalAssetsCost = 0;
    for (final asset in assets) {
      if (asset.deletedAt != null || !asset.isActive) continue;
      totalAssetsValue += asset.currentValue;
      totalAssetsCost += asset.costBasis;
    }

    // Deduplicate by templateId so each cicilan's remaining payoff is counted once.
    final seenTemplates = <String>{};
    var totalDebt = 0;
    for (final bill in bills) {
      final tpl = bill.template;
      if (tpl == null || tpl.deletedAt != null || !tpl.isActive) continue;
      if (tpl.billKind != 'INSTALLMENT') continue;
      if (!seenTemplates.add(tpl.id)) continue;
      totalDebt += bill.remainingToPayoff;
    }

    return NetWorthSummary(
      totalLiquidFunds: totalLiquid,
      totalAssetsValue: totalAssetsValue,
      totalAssetsCost: totalAssetsCost,
      totalInstallmentDebt: totalDebt,
    );
  }
}
