import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zaynaku/core/database/app_database.dart';
import 'package:zaynaku/core/update/app_update_service.dart';
import 'package:zaynaku/core/utils/storage_maintenance_service.dart';

void main() {
  test('AppUpdateService.downloadApkWithProgress streams chunks with throttled progress', () async {
    final tempDir = await Directory.systemTemp.createTemp('zaynaku_upd_test_');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const totalChunks = 40;
    const chunkSize = 16384; // 640 KB total across 40 chunks
    server.listen((req) async {
      req.response.contentLength = totalChunks * chunkSize;
      for (var i = 0; i < totalChunks; i++) {
        req.response.add(List<int>.filled(chunkSize, i % 251));
        await req.response.flush();
      }
      await req.response.close();
    });

    try {
      var progressCallbacks = 0;
      var lastReceived = 0;
      var lastTotal = 0;
      final path = await AppUpdateService.downloadApkWithProgress(
        url: 'http://${server.address.address}:${server.port}/test.apk',
        targetDirectory: tempDir,
        onProgress: (received, total) {
          progressCallbacks++;
          lastReceived = received;
          lastTotal = total;
        },
      );

      final outFile = File(path);
      expect(await outFile.exists(), isTrue);
      expect(await outFile.length(), totalChunks * chunkSize);
      expect(lastReceived, totalChunks * chunkSize);
      expect(lastTotal, totalChunks * chunkSize);
      expect(progressCallbacks, greaterThan(0));
      expect(progressCallbacks, lessThanOrEqualTo(totalChunks + 2));
    } finally {
      await server.close(force: true);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });

  test('AppUpdateService.selectBestApkAsset matches device ABI and falls back to universal', () {
    final assets = [
      {
        'name': 'zaynaku-v0.2.9-arm64-v8a.apk',
        'browser_download_url': 'https://example.com/arm64.apk',
        'size': 24000000,
      },
      {
        'name': 'zaynaku-v0.2.9-armeabi-v7a.apk',
        'browser_download_url': 'https://example.com/arm32.apk',
        'size': 21000000,
      },
      {
        'name': 'zaynaku-v0.2.9-universal.apk',
        'browser_download_url': 'https://example.com/universal.apk',
        'size': 68000000,
      },
    ];

    final arm64Pick = AppUpdateService.selectBestApkAsset(
      assets,
      const ['arm64-v8a', 'armeabi-v7a'],
    );
    expect(arm64Pick.url, 'https://example.com/arm64.apk');
    expect(arm64Pick.sizeBytes, 24000000);

    final arm32Pick = AppUpdateService.selectBestApkAsset(
      assets,
      const ['armeabi-v7a', 'armeabi'],
    );
    expect(arm32Pick.url, 'https://example.com/arm32.apk');
    expect(arm32Pick.sizeBytes, 21000000);

    final fallbackPick = AppUpdateService.selectBestApkAsset(
      assets,
      const ['x86_64'],
    );
    expect(fallbackPick.url, 'https://example.com/universal.apk');
    expect(fallbackPick.sizeBytes, 68000000);
  });

  test('StorageMaintenanceService cleans stale temp files, orphan receipts, and deleted tx receipt files', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final tempDir = await Directory.systemTemp.createTemp('zaynaku_tmp_clean_');
    final receiptsDir = await Directory.systemTemp.createTemp('zaynaku_rcpt_clean_');

    try {
      // 1. Stale temp files & updates folder
      final updatesSubdir = Directory(p.join(tempDir.path, 'updates'))..createSync();
      File(p.join(updatesSubdir.path, 'old.apk')).writeAsStringSync('apk');

      final staleTempFile = File(p.join(tempDir.path, 'old_export.pdf'))
        ..writeAsStringSync('pdf');
      await staleTempFile.setLastModified(
        DateTime.now().subtract(const Duration(days: 2)),
      );

      final freshTempFile = File(p.join(tempDir.path, 'fresh.jpg'))
        ..writeAsStringSync('img');

      final removedTemp = await StorageMaintenanceService.cleanupStaleTempFiles(
        tempDirectory: tempDir,
      );
      expect(removedTemp, 2); // updates/ + old_export.pdf
      expect(await updatesSubdir.exists(), isFalse);
      expect(await staleTempFile.exists(), isFalse);
      expect(await freshTempFile.exists(), isTrue);

      // 2. Active vs orphan receipts & deleteTransaction cleanup
      final hhId = await db.householdDao.ensureLocalHouseholdInitialized();
      final cats = await db.financeDao.watchBudgetCategories(hhId).first;

      final activeReceipt = File(p.join(receiptsDir.path, 'active.jpg'))
        ..writeAsStringSync('active');
      final deletedTxReceipt = File(p.join(receiptsDir.path, 'to_delete.jpg'))
        ..writeAsStringSync('del');
      final orphanReceipt = File(p.join(receiptsDir.path, 'orphan.jpg'))
        ..writeAsStringSync('orphan');

      await db.financeDao.addTransaction(
        householdId: hhId,
        txType: 'EXPENSE',
        amount: 25000,
        categoryId: cats.first.id,
        receiptPath: activeReceipt.path,
        note: 'Keep receipt',
      );
      final delTxId = await db.financeDao.addTransaction(
        householdId: hhId,
        txType: 'EXPENSE',
        amount: 35000,
        categoryId: cats.first.id,
        receiptPath: deletedTxReceipt.path,
        note: 'Delete receipt',
      );

      await db.financeDao.deleteTransaction(delTxId);
      expect(await deletedTxReceipt.exists(), isFalse);

      final removedOrphans = await StorageMaintenanceService.cleanupOrphanReceipts(
        db,
        receiptsDirectory: receiptsDir,
      );
      expect(removedOrphans, 1);
      expect(await orphanReceipt.exists(), isFalse);
      expect(await activeReceipt.exists(), isTrue);
    } finally {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      if (await receiptsDir.exists()) await receiptsDir.delete(recursive: true);
    }
  });
}
