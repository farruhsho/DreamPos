// Invoice photo → recognized page (plan_final §4, G9). Android, and the
// browser build with its own self-hosted tesseract.js (web_ocr.dart,
// docs/WEB.md): the Tesseract plugin has no Windows implementation, so every
// entry point is gated by [invoiceOcrSupportProvider].
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/painting.dart' show FileImage, ImageProvider, NetworkImage;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../../ocr/hocr.dart';
import '../../ocr/ocr_page.dart';
import '../../db/db_location.dart';
import '../camera/device_channel.dart';
import '../web_ocr.dart';

/// Whether invoice photos can be recognized here (Android, browsers with
/// WebAssembly; tests override).
final invoiceOcrSupportProvider = Provider<bool>((_) => kIsWeb ? webOcrSupported() : Platform.isAndroid);

/// The OCR engine (tests override with a fake).
final invoiceOcrProvider = Provider<InvoiceOcr>((_) => kIsWeb ? createWebInvoiceOcr() : const TesseractInvoiceOcr());

/// Where invoice photos come from (tests override with a fake).
final invoiceImageSourceProvider = Provider<InvoiceImageSource>(
  (_) => kIsWeb ? createWebInvoiceImageSource() : const DeviceInvoiceImageSource(),
);

/// The picture of an [InvoiceImage.path]: a file on Android, a `blob:` URL
/// in the browser build.
ImageProvider invoiceImage(String path) => kIsWeb ? NetworkImage(path) : FileImage(File(path));

/// Language sets offered for recognition (tessdata_fast names).
abstract final class OcrLangs {
  /// Default: Russian + Uzbek Latin (Latin covers ASCII names too).
  static const ruUz = 'rus+uzb';
  static const ruEn = 'rus+eng';
  static const uzCyrRu = 'uzb_cyrl+rus';

  /// All four: slower and heavier on memory.
  static const all = 'rus+eng+uzb+uzb_cyrl';
  static const values = [ruUz, ruEn, uzCyrRu, all];
}

/// A recognized page and how it was read: `hocr` (words with positions)
/// or `text` (the plugin's text call, no positions).
class OcrResult {
  const OcrResult(this.page, this.mode);
  final OcrPage page;
  final String mode;
}

abstract class InvoiceOcr {
  const InvoiceOcr();

  /// Recognizes [imagePath] with [langs] (`rus+uzb`…). One call at a time.
  Future<OcrResult> recognize(String imagePath, {required String langs});

  /// Image ready for OCR (rotation, size, gray); [rotate] in degrees.
  Future<String> prepare(String imagePath, {int rotate = 0});
}

/// Tesseract through the `tesseract_ocr` plugin. Uses the plugin's
/// `extractHocr` channel method (implemented on Android, not exposed by its
/// Dart API; the package version is pinned for that reason) and falls back
/// to `extractText`.
class TesseractInvoiceOcr extends InvoiceOcr {
  const TesseractInvoiceOcr();

  static const MethodChannel _plugin = MethodChannel('tesseract_ocr');
  static bool _busy = false;

  @override
  Future<String> prepare(String imagePath, {int rotate = 0}) => DeviceChannel.prepareImage(imagePath, rotate: rotate);

  @override
  Future<OcrResult> recognize(String imagePath, {required String langs}) async {
    if (_busy) throw PlatformException(code: 'BUSY', message: 'OCR is already running');
    _busy = true;
    try {
      final data = await DeviceChannel.copyTessdata();
      try {
        final hocr = await _plugin.invokeMethod<String>('extractHocr', {
          'imagePath': imagePath,
          'tessData': data,
          'language': langs,
        });
        final page = parseHocr(hocr ?? '');
        if (!page.isEmpty) return OcrResult(page, 'hocr');
      } catch (e) {
        debugPrint('TesseractInvoiceOcr.extractHocr: $e');
      }
      final text = await TesseractOcr.extractText(
        imagePath,
        config: OCRConfig(language: langs, engine: OCREngine.tesseract, tessDataPath: data),
      );
      return OcrResult(OcrPage.fromText(text), 'text');
    } finally {
      _busy = false;
    }
  }
}

/// A photo chosen or taken for import: a copy in the app's own folder and
/// the sha256 of the original bytes (D2).
class InvoiceImage {
  const InvoiceImage(this.path, this.hash);
  final String path;
  final String hash;
}

abstract class InvoiceImageSource {
  const InvoiceImageSource();

  /// Whether [takePhoto] works here (a camera app on Android).
  bool get canTakePhoto;
  Future<InvoiceImage?> takePhoto();

  /// Gallery / files (file_selector). [label] names the type group.
  Future<InvoiceImage?> pickImage(String label);

  /// A photo whose capture did not finish (process death), or null.
  Future<InvoiceImage?> pending();
  Future<void> clearPending();
}

class DeviceInvoiceImageSource extends InvoiceImageSource {
  const DeviceInvoiceImageSource();

  /// Originals kept on the phone for this long (never synced).
  static const keep = Duration(days: 90);

  @override
  bool get canTakePhoto => DeviceChannel.isSupported;

  @override
  Future<InvoiceImage?> takePhoto() async {
    final path = await DeviceChannel.takePhoto();
    return path == null ? null : _keep(await File(path).readAsBytes());
  }

  @override
  Future<InvoiceImage?> pickImage(String label) async {
    final f = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: label,
        extensions: const ['jpg', 'jpeg', 'png', 'webp'],
        mimeTypes: const ['image/jpeg', 'image/png', 'image/webp'],
        uniformTypeIdentifiers: const ['public.jpeg', 'public.png', 'org.webmproject.webp'],
      ),
    ]);
    if (f == null) return null;
    return _keep(await f.readAsBytes());
  }

  @override
  Future<InvoiceImage?> pending() async {
    final path = await DeviceChannel.pendingPhoto();
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    return bytes.isEmpty ? null : _keep(bytes);
  }

  @override
  Future<void> clearPending() => DeviceChannel.clearPendingPhoto();

  /// Copies the original to `<documents>/invoices/<sha256>.jpg` (local
  /// only) and purges copies older than [keep].
  Future<InvoiceImage> _keep(List<int> bytes) async {
    final hash = sha256.convert(bytes).toString();
    // one folder per store profile (the purge below must not touch another
    // store's copies)
    final dir = Directory(p.joinAll([
      (await getApplicationDocumentsDirectory()).path,
      'invoices',
      if (!DbLocation.isDefaultProfile) DbLocation.activeProfileId,
    ]));
    await dir.create(recursive: true);
    final dest = File(p.join(dir.path, '$hash.jpg'));
    if (!await dest.exists()) await dest.writeAsBytes(bytes, flush: true);
    await _purge(dir);
    return InvoiceImage(dest.path, hash);
  }

  Future<void> _purge(Directory dir) async {
    final limit = DateTime.now().subtract(keep);
    try {
      await for (final e in dir.list()) {
        if (e is File && (await e.lastModified()).isBefore(limit)) await e.delete();
      }
    } catch (e) {
      debugPrint('DeviceInvoiceImageSource purge: $e');
    }
  }
}
