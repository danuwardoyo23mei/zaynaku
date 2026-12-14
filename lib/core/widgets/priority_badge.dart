import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

enum BudgetPriority {
  p1(1, 'Prioritas 1 • Wajib', AppColors.priority1),
  p2(2, 'Prioritas 2 • Penting', AppColors.priority2),
  p3(3, 'Prioritas 3 • Fleksibel', AppColors.priority3);

  const BudgetPriority(this.level, this.label, this.color);

  final int level;
  final String label;
  final Color color;

  static BudgetPriority fromLevel(int level) {
    return switch (level) {
      1 => BudgetPriority.p1,
      2 => BudgetPriority.p2,
      _ => BudgetPriority.p3,
    };
  }
}

class PriorityBadge extends StatelessWidget {
  const PriorityBadge({
    super.key,
    required this.priority,
    this.compact = false,
  });

  final BudgetPriority priority;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = compact ? 'P${priority.level}' : priority.label;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: priority.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: priority.color.withValues(alpha: 0.28),
        ),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: priority.color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
