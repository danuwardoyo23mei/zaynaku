import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Formats integer Rupiah values consistently with dot thousand separators.
abstract final class MoneyFormatter {
  static final NumberFormat _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  static final NumberFormat _decimalFormat = NumberFormat.decimalPattern('id_ID');

  static String formatIdr(int amount) {
    if (amount < 0) {
      return '-${_idrFormat.format(amount.abs())}';
    }
    return _idrFormat.format(amount);
  }

  /// Formats integer with dot thousand separators without currency symbol (e.g. `1.500.000`).
  static String formatDigits(int amount) {
    if (amount < 0) {
      return '-${_decimalFormat.format(amount.abs())}';
    }
    return _decimalFormat.format(amount);
  }

  /// Parses formatted Rupiah/number string (e.g. `1.500.000` -> `1500000`).
  static int parseIdr(String input, {bool allowNegative = false}) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return 0;
    final isNegative = allowNegative && trimmed.startsWith('-');
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 0;
    final value = int.tryParse(digits) ?? 0;
    return isNegative ? -value : value;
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

/// Live thousand-separator TextInputFormatter using `.` grouping (e.g. `1.000.000`)
/// so users immediately see digit count and avoid extra-zero typos.
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  ThousandsSeparatorInputFormatter({
    this.allowNegative = false,
    this.maxDigits = 12,
  });

  final bool allowNegative;
  final int maxDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final isNegative = allowNegative && raw.startsWith('-');
    final selectionEnd = newValue.selection.end.clamp(0, raw.length);
    var digitsBeforeCursor = 0;
    for (var i = 0; i < selectionEnd; i++) {
      final code = raw.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        digitsBeforeCursor++;
      }
    }

    var digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      if (isNegative) {
        return const TextEditingValue(
          text: '-',
          selection: TextSelection.collapsed(offset: 1),
        );
      }
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    if (digitsOnly.length > maxDigits) {
      digitsOnly = digitsOnly.substring(0, maxDigits);
    }

    // Strip leading zeros unless the whole number is a single "0".
    final normalizedDigits = digitsOnly.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final formattedAbs = _groupThousands(normalizedDigits);
    final formatted = isNegative ? '-$formattedAbs' : formattedAbs;

    // Map digit-count cursor back onto the formatted string.
    var cursor = isNegative ? 1 : 0;
    var seenDigits = 0;
    for (var i = isNegative ? 1 : 0; i < formatted.length; i++) {
      if (seenDigits >= digitsBeforeCursor) break;
      final code = formatted.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        seenDigits++;
      }
      cursor = i + 1;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, formatted.length),
      ),
    );
  }

  static String _groupThousands(String digits) {
    final buf = StringBuffer();
    final len = digits.length;
    for (var i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(digits[i]);
    }
    return buf.toString();
  }
}
