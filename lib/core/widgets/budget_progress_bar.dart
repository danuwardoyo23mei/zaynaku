import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Soft, eye-friendly budget bar indicating safe (<80%), warning (80-100%), and over (>100%).
class BudgetProgressBar extends StatelessWidget {
  const BudgetProgressBar({
    super.key,
    required this.spent,
    required this.limit,
    this.height = 8,
  });

  final int spent;
  final int limit;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ratio = limit <= 0 ? (spent > 0 ? 1.1 : 0.0) : spent / limit;
    final clamped = ratio.clamp(0.0, 1.0);

    final Color barColor;
    if (ratio > 1.0) {
      barColor = AppColors.overTerracotta;
    } else if (ratio >= 0.8) {
      barColor = AppColors.warningAmber;
    } else {
      barColor = AppColors.safeGreen;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackColor =
        isDark ? AppColors.darkSurfaceVariant : AppColors.lightSurfaceVariant;

    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: clamped,
        minHeight: height,
        backgroundColor: trackColor,
        valueColor: AlwaysStoppedAnimation<Color>(barColor),
      ),
    );
  }
}
