// Photo field of the product editor (CSI SCR-CAT-03 «Основное → фото»):
// preview, «Добавить фото» / «Заменить» / «Удалить». The file comes from
// file_selector (jpg, jpeg, png, webp); the picker is a provider so tests can
// inject a fake one. The picked image is checked and downscaled at once (M04
// `preparePhoto`), stored when the product is saved.
//
// Every failure gets its own message (dialog failed / file unreadable / too
// large / not an image) and a `handled` line in the crash log (ПР‑127) with
// the step and the file name, never the folder path: release builds drop
// debugPrint, and one generic "could not open the file dialog" for every
// cause left the owner's "photo froze" report undiagnosable.
import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/design/design.dart';
import '../../core/diagnostics/crash_log.dart';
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
  String? _error;

  Future<void> _pick() async {
    if (_busy || _photoDialogOpen) return;
    final l = context.l10n;
    final picker = ref.read(productPhotoPickerProvider);
    final log = ref.read(crashLogProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    var step = 'dialog';
    String? name;
    try {
      final PickedPhoto? picked;
      _photoDialogOpen = true;
      try {
        picked = await picker(l.prodPhotoFileTypes);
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
      debugPrint('Product photo failed ($step): $e');
      log?.record(e, st, kind: CrashKinds.handled, context: 'product photo: $step');
      if (mounted) setState(() => _error = _message(l, e, step, name));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    final stored = id == null ? null : ref.watch(productPhotosProvider.select((s) => s.imageOf(id)));
    final edit = widget.edit;
    final ImageProvider? image = switch (edit) {
      PhotoSet(:final photo) => MemoryImage(photo.bytes),
      PhotoRemoved() => null,
      null => stored,
    };
    final has = image != null;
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
        loading: _busy,
        onPressed: _busy ? null : _pick,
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
