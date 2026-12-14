/// Deterministic conflict resolution rules for multi-device household sync.
abstract final class SyncConflictResolver {
  static const Map<String, int> _billStatusPrecedence = {
    'UPCOMING': 1,
    'REMINDED': 2,
    'SNOOZED': 3,
    'UNPAID_PENDING': 4,
    'PAID': 5,
  };

  /// On bill instances, `PAID` (backed by a real transaction) always outranks
  /// `UNPAID_PENDING`, `SNOOZED`, or `REMINDED` even if edited offline earlier.
  static bool shouldApplyRemoteBillInstance({
    required String localStatus,
    required DateTime localUpdatedAt,
    required String remoteStatus,
    required DateTime remoteUpdatedAt,
  }) {
    final localRank = _billStatusPrecedence[localStatus] ?? 0;
    final remoteRank = _billStatusPrecedence[remoteStatus] ?? 0;

    if (localStatus == 'PAID' && remoteStatus != 'PAID') {
      return false;
    }
    if (remoteStatus == 'PAID' && localStatus != 'PAID') {
      return true;
    }
    if (remoteUpdatedAt.isAfter(localUpdatedAt)) {
      return true;
    }
    if (remoteUpdatedAt.isAtSameMomentAs(localUpdatedAt)) {
      return remoteRank >= localRank;
    }
    return false;
  }

  /// Standard Last-Write-Wins (LWW) comparison for budgets & income entries.
  static bool shouldApplyRemoteLww({
    required DateTime localUpdatedAt,
    required DateTime remoteUpdatedAt,
  }) {
    return remoteUpdatedAt.isAfter(localUpdatedAt);
  }
}
