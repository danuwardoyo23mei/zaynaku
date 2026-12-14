import 'package:flutter/material.dart';
import '../theme/app_typography.dart';
import '../utils/money_formatter.dart';

/// Displays Rupiah amounts with tabular figures so columns align cleanly.
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.amount,
    this.style,
    this.signed = false,
    this.color,
    this.textAlign,
  });

  final int amount;
  final TextStyle? style;
  final bool signed;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final baseStyle = (style ?? Theme.of(context).textTheme.titleMedium!).copyWith(
      color: color,
    );
    final formatted = signed
        ? MoneyFormatter.formatSignedIdr(amount)
        : MoneyFormatter.formatIdr(amount);

    return Text(
      formatted,
      textAlign: textAlign,
      style: AppTypography.tabularNumeric(baseStyle),
    );
  }
}
