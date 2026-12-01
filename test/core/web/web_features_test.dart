// Pure-Dart parts of the browser features (docs/WEB.md): camera scanner
// engine choice, invoice photo index, OCR image size, backup header fix.
import 'dart:typed_data';

import 'package:dreampos/core/db/web_db.dart';
import 'package:dreampos/core/hardware/web/web_ocr_shared.dart';
import 'package:dreampos/core/hardware/web/web_scan_shared.dart';
import 'package:dreampos/core/hardware/web_ocr.dart' as web_ocr;
import 'package:dreampos/core/hardware/web_scan.dart' as web_scan;
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _db({required int write, required int read, int userVersion = 7}) {
  final b = Uint8List(4096);
  b.setAll(0, 'SQLite format 3'.codeUnits);
  b[15] = 0;
  b[18] = write;
  b[19] = read;
  ByteData.sublistView(b, 60, 64).setUint32(0, userVersion);
  return b;
}

void main() {
  group('camera scanner (web)', () {
    test('the native detector is used only with retail codes', () {
      expect(nativeFormatsUsable(['qr_code', 'ean_13', 'code_128']), isTrue);
      expect(nativeFormatsUsable(['qr_code']), isFalse);
      expect(nativeFormatsUsable(const []), isFalse);
    });

    test('zxing files are self-hosted under vendor/', () {
      expect(ZxingFiles.script, 'vendor/zxing-wasm/3.1.6/index.js');
      expect(ZxingFiles.wasm, 'vendor/zxing-wasm/3.1.6/zxing_reader.wasm');
      expect(ZxingFiles.script, isNot(contains('//')));
    });

    test('native builds never use the browser scanner', () async {
      expect(web_scan.WebScan.cameraPresent, isFalse);
      expect(web_scan.WebScan.hasBarcodeDetector, isFalse);
      expect(await web_scan.WebScan.prepare(), WebScanEngine.none);
    });
  });

  group('invoice OCR (web)', () {
    test('engine files are self-hosted', () {
      for (final f in [TesseractFiles.script, TesseractFiles.worker, TesseractFiles.core, TesseractFiles.langs]) {
        expect(f, isNot(contains('://')), reason: f);
      }
      expect(TesseractFiles.core, endsWith('/'));
    });

    test('photo index round trip and purge after the keep period', () {
      final now = DateTime(2026, 12, 1);
      final idx = InvoicePhotoIndex({
        'old': now.subtract(const Duration(days: 91)).millisecondsSinceEpoch,
        'new': now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
      });
      final back = InvoicePhotoIndex.decode(idx.encode());
      expect(back.storedAt.keys, unorderedEquals(['old', 'new']));
      expect(back.takeExpired(now, const Duration(days: 90)), ['old']);
      expect(back.storedAt.keys, ['new']);
    });

    test('a damaged index is empty, not an error', () {
      expect(InvoicePhotoIndex.decode('{oops').storedAt, isEmpty);
      expect(InvoicePhotoIndex.decode(null).storedAt, isEmpty);
      expect(InvoicePhotoIndex.decode('[1,2]').storedAt, isEmpty);
    });

    test('the long side is limited to 3200 px, the ratio kept', () {
      expect(ocrTargetSize(1200, 1600), (width: 1200, height: 1600));
      expect(ocrTargetSize(4000, 3000), (width: 3200, height: 2400));
      expect(ocrTargetSize(3000, 6400), (width: 1500, height: 3200));
      expect(ocrTargetSize(0, 0), (width: 0, height: 0));
    });

    test('native builds report no browser OCR', () {
      expect(web_ocr.webOcrSupported(), isFalse);
    });
  });

  group('backups (web)', () {
    test('a WAL header becomes a rollback-journal header, the rest unchanged', () {
      final wal = _db(write: 2, read: 2);
      final out = WebDb.rollbackJournalHeader(wal);
      expect(out[18], 1);
      expect(out[19], 1);
      expect(wal[18], 2, reason: 'the input is not changed');
      expect(out.sublist(20), wal.sublist(20));
      expect(WebDb.checkRestoreBytes(out), isNull);
    });

    test('a rollback-journal file is returned as it is', () {
      final plain = _db(write: 1, read: 1);
      expect(identical(WebDb.rollbackJournalHeader(plain), plain), isTrue);
      final short = Uint8List(10);
      expect(identical(WebDb.rollbackJournalHeader(short), short), isTrue);
    });

    test('a copy of a newer schema is refused', () {
      expect(WebDb.checkRestoreBytes(_db(write: 1, read: 1, userVersion: 8), schemaVersion: 7), 'newer');
    });

    test('CSV export text has a BOM and CRLF lines', () {
      expect(BackupService.csvText(['a;b', 'c;d']), '\uFEFFa;b\r\nc;d\r\n');
    });
  });
}
