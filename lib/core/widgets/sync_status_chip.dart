import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

enum SyncVisualState { synced, syncing, offlinePending }

class SyncStatusChip extends StatelessWidget {
  const SyncStatusChip({
    super.key,
    required this.state,
    this.pendingCount = 0,
    this.onTap,
  });

  final SyncVisualState state;
  final int pendingCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, Color color) = switch (state) {
      SyncVisualState.synced => (
          Icons.cloud_done_outlined,
          'Tersinkron',
          AppColors.safeGreen,
        ),
      SyncVisualState.syncing => (
          Icons.sync_rounded,
          'Menyinkronkan...',
          AppColors.priority2,
        ),
      SyncVisualState.offlinePending => (
          Icons.cloud_off_rounded,
          pendingCount > 0 ? 'Offline ($pendingCount antre)' : 'Mode Offline',
          AppColors.warningAmber,
        ),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
