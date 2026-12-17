import 'dart:io';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../database/app_database.dart';
import '../update/app_update_service.dart';

/// Keeps local app storage lean by removing leftover update APKs, stale temp files,
/// orphaned receipt photos from deleted transactions, and compacting SQLite WAL.
abstract final class StorageMaintenanceService {
  static Future<void> runStartupCleanup(AppDatabase db) async {
    await AppUpdateService.cleanupCachedInstallers();
    await cleanupStaleTempFiles();
    await cleanupOrphanReceipts(db);
    await compactDatabase(db);
  }

  /// Removes Zaynaku-owned temporary files (e.g. updates, image_picker, exported PDFs)
  /// older than 24 hours without touching system/plugin cache folders.
  static Future<int> cleanupStaleTempFiles({
    Directory? tempDirectory,
    Duration maxAge = const Duration(hours: 24),
    DateTime? now,
  }) async {
    var removed = 0;
    try {
      final dir = tempDirectory ?? await getTemporaryDirectory();
      if (!await dir.exists()) return 0;
      final cutoff = (now ?? DateTime.now()).subtract(maxAge);

      await for (final entity in dir.list(followLinks: false)) {
        try {
          final name = p.basename(entity.path);
          if (name == 'updates') {
            await entity.delete(recursive: true);
            removed++;
            continue;
          }
          if (entity is! File) continue;
          final lower = name.toLowerCase();
          final isOwnedTemp = lower.endsWith('.pdf') ||
              lower.startsWith('laporan-zaynaku') ||
              lower.startsWith('image_picker') ||
              lower.startsWith('scaled_') ||
              lower.startsWith('cap');
          if (!isOwnedTemp) continue;
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
            removed++;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return removed;
  }

  /// Deletes receipt photos in `<appSupport>/receipts` that are no longer referenced
  /// by any active (non-deleted) transaction.
  static Future<int> cleanupOrphanReceipts(
    AppDatabase db, {
    Directory? receiptsDirectory,
  }) async {
    var removed = 0;
    try {
      final Directory dir;
      if (receiptsDirectory != null) {
        dir = receiptsDirectory;
      } else {
        final baseDir = await getApplicationSupportDirectory();
        dir = Directory(p.join(baseDir.path, 'receipts'));
      }
      if (!await dir.exists()) return 0;

      final activeRows = await (db.select(db.transactions)
            ..where(
              (t) => t.deletedAt.isNull() & t.receiptPath.isNotNull(),
            ))
          .get();

      final activeBasenames = <String>{};
      for (final tx in activeRows) {
        final raw = tx.receiptPath?.trim();
        if (raw != null && raw.isNotEmpty) {
          activeBasenames.add(p.basename(raw));
        }
      }

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final base = p.basename(entity.path);
          if (!activeBasenames.contains(base)) {
            try {
              await entity.delete();
              removed++;
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return removed;
  }

  static Future<void> compactDatabase(AppDatabase db) async {
    try {
      await db.customStatement('PRAGMA optimize;');
    } catch (_) {}
  }
}
