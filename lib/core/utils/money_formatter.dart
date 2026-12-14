import 'package:intl/intl.dart';

/// Formats integer Rupiah values consistently with dot thousand separators.
abstract final class MoneyFormatter {
  static final NumberFormat _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  static String formatIdr(int amount) {
    if (amount < 0) {
      return '-${_idrFormat.format(amount.abs())}';
    }
    return _idrFormat.format(amount);
  }

  /// Explicit +/- prefix for cashflow deltas and over-budget variances.
  static String formatSignedIdr(int delta) {
    if (delta > 0) {
      return '+${_idrFormat.format(delta)}';
    }
    if (delta < 0) {
      return '-${_idrFormat.format(delta.abs())}';
    }
    return _idrFormat.format(0);
  }
}
