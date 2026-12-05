// Photo field of the product editor (CSI SCR-CAT-03 «Основное → фото»):
// preview, «Добавить фото» / «Заменить» / «Снять фото» / «Удалить». The file
// comes from file_selector (jpg, jpeg, png, webp), the shot from the camera
// (the owner, 2026-12-05: «невозможно добавить фото товара с камеры»):
// Android takes it with the system camera app (`DeviceChannel.takePhoto`, as
// the invoice photo does), a phone's browser with the camera input of the web
// invoice photo; Windows and a computer's browser have no camera button. The
// picker and the camera are providers so tests can inject fakes. A picked
// file or a shot is checked and downscaled at once (M04 `preparePhoto`),
// stored when the product is saved (and recorded for sync there, like any
// photo).
//
// Every failure gets its own message (dialog failed / file unreadable / too
// large / not an image; camera refused / missing / failed, shot unreadable)
// and a `handled` line in the crash log (ПР‑127) with the step and the file
// name, never the folder path: release builds drop debugPrint, and one
// generic "could not open the file dialog" for every cause left the owner's
// "photo froze" report undiagnosable.
import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/design/design.dart';
import '../../core/diagnostics/crash_log.dart';
import '../../core/hardware/camera/device_channel.dart';
import '../../core/hardware/web_camera.dart';
import '../../core/platform/platform_info.dart';
import '../../core/widgets/product_photo.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';
import 'product_ui.dart';

/// A file chosen by the user. Its bytes are loaded by [read] after the file
/// dialog has closed, so a slow read (a cloud placeholder, a network share)
/// can be timed out without touching the dialog.
class PickedPhoto {
  PickedPhoto(this.name, Uint8List bytes) : _read = (() async => bytes);

  /// [read] loads the file (may throw [PhotoPickException]).
  PickedPhoto.lazy(this.name, Future<Uint8List> Function() read) : _read = read;

  /// File name without the folder.
  final String name;
  final Future<Uint8List> Function() _read;

  Future<Uint8List> read() => _read();
}

/// What went wrong while picking a photo.
enum PhotoPickFailure {
  /// The system file dialog could not be shown.
  dialog,

  /// The chosen file could not be read (no local path, access denied, a
  /// read that never finished).
  unreadable,

  /// The file is over [ProductPhotoStore.maxFileBytes].
  tooLarge,

  /// The camera permission was refused (Android).
  cameraDenied,

  /// There is no camera app on the device.
  noCamera,

  /// The camera could not be opened (already open, another error).
  camera,
}

/// A failed photo pick. [detail] is for the log and never holds the folder
/// path (it contains the Windows user name).
class PhotoPickException implements Exception {
  const PhotoPickException(this.failure, {this.fileName, this.detail});
  final PhotoPickFailure failure;
  final String? fileName;
  final String? detail;
  @override
  String toString() => 'PhotoPickException(${failure.name}${fileName == null ? '' : ', $fileName'}): $detail';
}

/// Opens a file dialog for one image; null when cancelled. [label] names the
/// file type group («Изображения»).
typedef ProductPhotoPicker = Future<PickedPhoto?> Function(String label);

Future<PickedPhoto?> pickPhotoWithFileSelector(String label) async {
  final XFile? file;
  try {
    file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: label,
        extensions: ProductPhotoStore.extensions,
        mimeTypes: const ['image/jpeg', 'image/png', 'image/webp'],
        uniformTypeIdentifiers: const ['public.jpeg', 'public.png', 'org.webmproject.webp'],
      ),
    ]);
  } catch (e) {
    throw PhotoPickException(PhotoPickFailure.dialog, detail: '$e');
  }
  if (file == null) return null;
  final chosen = file;
  final path = chosen.path;
  final name = chosen.name.isNotEmpty ? chosen.name : p.basename(path);
  String clean(Object e) =>
      path.isEmpty ? '$e' : '$e'.replaceAll(path, name).replaceAll(path.replaceAll(r'\', '/'), name);
  return PickedPhoto.lazy(name, () async {
    // a shell item without a file system path (a phone, a library item)
    if (path.isEmpty) {
      throw PhotoPickException(PhotoPickFailure.unreadable, fileName: name, detail: 'no file path');
    }
    final int length;
    try {
      length = await chosen.length();
    } catch (e) {
      throw PhotoPickException(PhotoPickFailure.unreadable, fileName: name, detail: clean(e));
    }
    // refuse a huge file before it is read into memory
    if (length > ProductPhotoStore.maxFileBytes) {
      throw PhotoPickException(PhotoPickFailure.tooLarge, fileName: name, detail: '$length bytes');
    }
    try {
      return await chosen.readAsBytes();
    } catch (e) {
      throw PhotoPickException(PhotoPickFailure.unreadable, fileName: name, detail: clean(e));
    }
  });
}

/// The photo file picker (overridden in tests).
final productPhotoPickerProvider = Provider<ProductPhotoPicker>((ref) => pickPhotoWithFileSelector);

/// Takes one photo with the camera; null when cancelled. Throws
/// [PhotoPickException] ([PhotoPickFailure.cameraDenied], [PhotoPickFailure.noCamera],
/// [PhotoPickFailure.camera]); the returned shot's [PickedPhoto.read] may
/// throw one too ([PhotoPickFailure.unreadable], [PhotoPickFailure.tooLarge]).
typedef ProductPhotoCamera = Future<PickedPhoto?> Function();

/// The camera of a platform, or null where there is no camera path (Windows
/// and other desktops, a computer's browser, the iOS app): no «Снять фото».
ProductPhotoCamera? productPhotoCameraFor({
  required bool web,
  required bool phoneBrowser,
  required TargetPlatform platform,
}) {
  if (web) return phoneBrowser ? takePhotoWithBrowserCamera : null;
  return platform == TargetPlatform.android ? takePhotoWithDeviceCamera : null;
}

/// The camera of this device, null when it has none (overridden in tests).
final productPhotoCameraProvider = Provider<ProductPhotoCamera?>((ref) => productPhotoCameraFor(
      web: kIsWeb,
      phoneBrowser: kIsWeb && PlatformInfo.isPhoneBrowser,
      platform: defaultTargetPlatform,
    ));

/// Paths and URIs in a message for the log (the Windows user name, the app
/// folder): replaced with `…`. No lookbehind: Safari before 16.4 refuses the
/// pattern (the browser build runs this too).
String scrubPhotoPaths(String text) => text.replaceAllMapped(
    RegExp(r'''(^|[\s(='"{\[])(?:[A-Za-z][\w+.-]*://|[A-Za-z]:[\\/]|/)[^\s,;)}\]'"]*'''), (m) => '${m[1]}…');

/// Android: the system camera app ([take], `DeviceChannel.takePhoto`; the
/// invoice photo uses it too). The shot is a JPEG in the app cache; it is
/// read once and deleted (the photo store keeps its own downscaled copy).
Future<PickedPhoto?> takePhotoWithDeviceCamera({Future<String?> Function() take = DeviceChannel.takePhoto}) async {
  final String? path;
  try {
    path = await take();
  } on PlatformException catch (e) {
    throw PhotoPickException(
      switch (e.code) {
        'CAMERA_DENIED' => PhotoPickFailure.cameraDenied,
        'NO_CAMERA_APP' => PhotoPickFailure.noCamera,
        _ => PhotoPickFailure.camera,
      },
      detail: 'PlatformException(${e.code}, ${scrubPhotoPaths(e.message ?? '')})',
    );
  } catch (e) {
    throw PhotoPickException(PhotoPickFailure.camera, detail: scrubPhotoPaths('$e'));
  }
  if (path == null || path.isEmpty) return null; // cancelled
  final shot = path;
  final name = p.basename(shot);
  String clean(Object e) => scrubPhotoPaths('$e'.replaceAll(shot, name));
  return PickedPhoto.lazy(name, () async {
    final file = File(shot);
    try {
      final length = await file.length();
      if (length > ProductPhotoStore.maxFileBytes) {
        throw PhotoPickException(PhotoPickFailure.tooLarge, fileName: name, detail: '$length bytes');
      }
      return await file.readAsBytes();
    } on PhotoPickException {
      rethrow;
    } catch (e) {
      throw PhotoPickException(PhotoPickFailure.unreadable, fileName: name, detail: clean(e));
    } finally {
      try {
        await file.delete();
      } catch (_) {
        // a cache file: Android clears it when space runs low
      }
    }
  });
}

/// A phone's browser: the camera input of the web invoice photo. Called
/// straight from the button's handler (the browser opens the camera only
/// during the tap). A browser that never reports a closed camera frees the
/// button a few seconds after the page is back ([captureWebCameraPhoto]).
Future<PickedPhoto?> takePhotoWithBrowserCamera() async {
  final Uint8List? bytes;
  try {
    bytes = await captureWebCameraPhoto(cancelAfterReturn: const Duration(seconds: 5));
  } catch (e) {
    throw PhotoPickException(PhotoPickFailure.camera, detail: scrubPhotoPaths('$e'));
  }
  if (bytes == null || bytes.isEmpty) return null;
  return PickedPhoto('camera.jpg', bytes);
}

/// Photo change made in the editor, applied on save.
sealed class PhotoEdit {
  const PhotoEdit();
}

/// A new photo, already checked and downscaled by [preparePhoto]; stored
/// as is on save (no second decode).
class PhotoSet extends PhotoEdit {
  const PhotoSet(this.photo);
  final PreparedPhoto photo;

  /// The bytes that will be stored (preview).
  Uint8List get bytes => photo.bytes;
}

/// The current photo is removed.
class PhotoRemoved extends PhotoEdit {
  const PhotoRemoved();
}

/// Stores [edit] for [productId] (after the product was saved).
Future<void> applyPhotoEdit(WidgetRef ref, String productId, PhotoEdit? edit) async {
  final n = ref.read(productPhotosProvider.notifier);
  switch (edit) {
    case PhotoSet(:final photo):
      await n.setPrepared(productId, photo);
    case PhotoRemoved():
      await n.removePhoto(productId);
    case null:
      break;
  }
}

class ProductPhotoField extends ConsumerStatefulWidget {
  const ProductPhotoField({super.key, required this.productId, required this.edit, required this.onChanged});

  /// Product being edited (null for a new product).
  final String? productId;

  /// Pending change, owned by the editor.
  final PhotoEdit? edit;
  final ValueChanged<PhotoEdit?> onChanged;

  @override
  ConsumerState<ProductPhotoField> createState() => _ProductPhotoFieldState();
}

/// Longest wait for reading and checking the chosen file. The dialog itself
/// is never timed out: freeing the button while it is open would let a
/// second dialog open inside the first one's message loop.
const photoReadTimeout = Duration(seconds: 20);

/// A file dialog is open (any photo field): one at a time.
bool _photoDialogOpen = false;

class _ProductPhotoFieldState extends ConsumerState<ProductPhotoField> {
  bool _busy = false;

  /// The running pick is a camera shot (its button shows the spinner).
  bool _fromCamera = false;
  String? _error;

  /// The camera permission was refused: «Открыть настройки» (Android).
  bool _cameraDenied = false;

  void _pick() {
    final picker = ref.read(productPhotoPickerProvider);
    final label = context.l10n.prodPhotoFileTypes;
    unawaited(_load(() => picker(label), camera: false));
  }

  void _take() {
    final camera = ref.read(productPhotoCameraProvider);
    if (camera != null) unawaited(_load(camera, camera: true));
  }

  /// Opens the dialog or the camera ([open], called before any `await`: a
  /// browser opens its camera only during the tap), then reads, checks and
  /// downscales the photo.
  Future<void> _load(Future<PickedPhoto?> Function() open, {required bool camera}) async {
    if (_busy || _photoDialogOpen) return;
    final l = context.l10n;
    final log = ref.read(crashLogProvider);
    setState(() {
      _busy = true;
      _fromCamera = camera;
      _error = null;
      _cameraDenied = false;
    });
    var step = camera ? 'open' : 'dialog';
    String? name;
    try {
      final PickedPhoto? picked;
      _photoDialogOpen = true;
      try {
        picked = await open();
      } finally {
        _photoDialogOpen = false;
      }
      if (picked == null) return; // cancelled
      name = picked.name;
      step = 'read';
      Future<PreparedPhoto> load() async {
        final bytes = await picked!.read();
        step = 'decode';
        return preparePhoto(bytes);
      }

      final prepared = await load().timeout(photoReadTimeout);
      if (!mounted) return;
      widget.onChanged(PhotoSet(prepared));
    } catch (e, st) {
      // a localized message; the details go to the crash log (release)
      final where = camera ? 'product photo (camera): $step' : 'product photo: $step';
      debugPrint('$where failed: $e');
      log?.record(e, st, kind: CrashKinds.handled, context: where);
      if (mounted) {
        setState(() {
          _error = camera ? _cameraMessage(l, e, step) : _message(l, e, step, name);
          _cameraDenied = e is PhotoPickException && e.failure == PhotoPickFailure.cameraDenied;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The message for a failed camera shot at [step]; never the exception
  /// text, never the cache file name.
  static String _cameraMessage(AppLocalizations l, Object e, String step) {
    String tooLarge() =>
        l.prodPhotoErrShotTooLarge('${ProductPhotoStore.maxPixels ~/ 1000000}', '${ProductPhotoStore.maxDecodeSide}');
    return switch (e) {
      PhotoPickException(failure: PhotoPickFailure.cameraDenied) => l.prodPhotoErrCameraDenied,
      PhotoPickException(failure: PhotoPickFailure.noCamera) => l.prodPhotoErrNoCamera,
      PhotoPickException(failure: PhotoPickFailure.camera || PhotoPickFailure.dialog) => l.prodPhotoErrCamera,
      PhotoPickException(failure: PhotoPickFailure.tooLarge) => tooLarge(),
      ProductPhotoException(tooLarge: true) => tooLarge(),
      _ when step == 'open' => l.prodPhotoErrCamera,
      _ => l.prodPhotoErrShot,
    };
  }

  /// The message for a failure at [step]; never the exception text.
  static String _message(AppLocalizations l, Object e, String step, String? name) {
    final file = name ?? '';
    // All three limits: a wide panorama under 30 MB and 50 MP is refused
    // for its long side alone.
    String tooLarge() => l.prodPhotoErrTooLarge(file, '${ProductPhotoStore.maxFileBytes ~/ (1024 * 1024)}',
        '${ProductPhotoStore.maxPixels ~/ 1000000}', '${ProductPhotoStore.maxDecodeSide}');
    return switch (e) {
      PhotoPickException(failure: PhotoPickFailure.dialog) => l.prodPhotoErrPick,
      PhotoPickException(failure: PhotoPickFailure.tooLarge) => tooLarge(),
      PhotoPickException(:final fileName) => l.prodPhotoErrUnreadable(fileName ?? file),
      ProductPhotoException(tooLarge: true) => tooLarge(),
      ProductPhotoException() => l.prodPhotoErrRead(file),
      TimeoutException() => l.prodPhotoErrUnreadable(file),
      _ => switch (step) {
          'dialog' => l.prodPhotoErrPick,
          'read' => l.prodPhotoErrUnreadable(file),
          _ => l.prodPhotoErrRead(file),
        },
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final id = widget.productId;
    final stored = id == null ? null : ref.watch(productPhotosProvider.select((s) => s.photoOf(id)));
    final edit = widget.edit;
    final ImageProvider? image = switch (edit) {
      PhotoSet(:final photo) => MemoryImage(photo.bytes),
      PhotoRemoved() => null,
      null => stored,
    };
    final has = image != null;
    final camera = ref.watch(productPhotoCameraProvider);
    final preview = SizedBox.square(
      key: const Key('product-photo-preview'),
      dimension: DdSizesTokens.avatarXl * 2,
      child: ClipRRect(
        borderRadius: DdRadius.borderLg,
        child: DdProductPhoto(image: image, iconSize: DdSizesTokens.iconLg),
      ),
    );
    final buttons = Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
      PBtn(
        key: const Key('product-photo-pick'),
        variant: DdButtonVariant.secondary,
        small: true,
        icon: has ? DdIcons.refresh : DdIcons.plus,
        label: has ? l.prodPhotoReplace : l.prodPhotoAdd,
        loading: _busy && !_fromCamera,
        onPressed: _busy ? null : _pick,
      ),
      if (camera != null)
        PBtn(
          key: const Key('product-photo-camera'),
          variant: DdButtonVariant.secondary,
          small: true,
          icon: DdIcons.camera,
          label: l.prodPhotoTake,
          loading: _busy && _fromCamera,
          onPressed: _busy ? null : _take,
        ),
      if (has)
        PBtn(
          key: const Key('product-photo-remove'),
          variant: DdButtonVariant.ghost,
          small: true,
          icon: DdIcons.trash,
          label: l.commonDelete,
          onPressed: _busy
              ? null
              : () {
                  setState(() => _error = null);
                  widget.onChanged(stored == null ? null : const PhotoRemoved());
                },
        ),
      // a refused permission is asked again only from the system settings
      if (_cameraDenied && !kIsWeb)
        PBtn(
          key: const Key('product-photo-camera-settings'),
          variant: DdButtonVariant.ghost,
          small: true,
          icon: DdIcons.settings,
          label: l.coreScanOpenSettings,
          onPressed: () => unawaited(DeviceChannel.openAppSettings()),
        ),
    ]);
    return DdField(
      label: l.prodPhoto,
      helper: l.prodPhotoHint,
      errorText: _error,
      labelsChild: false,
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        preview,
        const SizedBox(width: DdSpace.s16),
        Expanded(child: buttons),
      ]),
    );
  }
}
