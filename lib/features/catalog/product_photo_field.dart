// Photo field of the product editor (CSI SCR-CAT-03 «Основное → фото»):
// preview, «Добавить фото» / «Заменить» / «Удалить». The file comes from
// file_selector (jpg, jpeg, png, webp); the picker is a provider so tests can
// inject a fake one. The picked image is checked and downscaled at once (M04
// `preparePhoto`), stored when the product is saved.
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/widgets/product_photo.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';
import 'product_ui.dart';

/// A file chosen by the user.
class PickedPhoto {
  const PickedPhoto(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// Opens a file dialog for one image; null when cancelled. [label] names the
/// file type group («Изображения»).
typedef ProductPhotoPicker = Future<PickedPhoto?> Function(String label);

Future<PickedPhoto?> pickPhotoWithFileSelector(String label) async {
  final file = await openFile(acceptedTypeGroups: [
    XTypeGroup(
      label: label,
      extensions: ProductPhotoStore.extensions,
      mimeTypes: const ['image/jpeg', 'image/png', 'image/webp'],
      uniformTypeIdentifiers: const ['public.jpeg', 'public.png', 'org.webmproject.webp'],
    ),
  ]);
  if (file == null) return null;
  // refuse a huge file before it is read into memory
  if (await file.length() > ProductPhotoStore.maxFileBytes) {
    throw ProductPhotoException('file too large: ${file.name}');
  }
  return PickedPhoto(file.name, await file.readAsBytes());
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

class _ProductPhotoFieldState extends ConsumerState<ProductPhotoField> {
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    if (_busy) return;
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await ref.read(productPhotoPickerProvider)(l.prodPhotoFileTypes);
      if (picked == null) return;
      try {
        final prepared = await preparePhoto(picked.bytes);
        widget.onChanged(PhotoSet(prepared));
      } catch (e) {
        debugPrint('Product photo not read: $e');
        if (mounted) setState(() => _error = l.prodPhotoErrRead(picked.name));
      }
    } catch (e) {
      // the dialog itself failed (no portal on Linux, unreadable file, too
      // large): a localized message, the details go to the log
      debugPrint('Product photo picker failed: $e');
      if (mounted) setState(() => _error = l.prodPhotoErrPick);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
