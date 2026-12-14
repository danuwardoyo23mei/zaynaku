import 'package:flutter_test/flutter_test.dart';
import 'package:zaynaku/core/sync/sync_conflict_resolver.dart';

void main() {
  test('PAID status always wins over UNPAID_PENDING even if UNPAID is newer', () {
    final localTime = DateTime.utc(2026, 12, 10, 8, 0);
    final remoteTime = DateTime.utc(2026, 12, 10, 9, 0);

    // Local already PAID, remote marks UNPAID_PENDING later -> reject remote
    expect(
      SyncConflictResolver.shouldApplyRemoteBillInstance(
        localStatus: 'PAID',
        localUpdatedAt: localTime,
        remoteStatus: 'UNPAID_PENDING',
        remoteUpdatedAt: remoteTime,
      ),
      isFalse,
    );

    // Local is UNPAID_PENDING later, remote is PAID earlier -> accept remote PAID
    expect(
      SyncConflictResolver.shouldApplyRemoteBillInstance(
        localStatus: 'UNPAID_PENDING',
        localUpdatedAt: remoteTime,
        remoteStatus: 'PAID',
        remoteUpdatedAt: localTime,
      ),
      isTrue,
    );
  });

  test('LWW applies remote only when remote timestamp is strictly newer', () {
    final t1 = DateTime.utc(2026, 12, 10, 10, 0);
    final t2 = DateTime.utc(2026, 12, 10, 10, 5);

    expect(
      SyncConflictResolver.shouldApplyRemoteLww(
        localUpdatedAt: t1,
        remoteUpdatedAt: t2,
      ),
      isTrue,
    );
    expect(
      SyncConflictResolver.shouldApplyRemoteLww(
        localUpdatedAt: t2,
        remoteUpdatedAt: t1,
      ),
      isFalse,
    );
  });
}
