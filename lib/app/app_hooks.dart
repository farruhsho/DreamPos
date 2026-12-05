import 'package:flutter_riverpod/misc.dart' show Override;

import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/widgets/product_hooks.dart';
import '../features/catalog/price_labels.dart' show showPriceLabelsDialog;
import '../features/catalog/product_editor.dart' show openProductEditor;
import '../features/catalog/spec_card_dialog.dart' show showSpecCardDialog;

/// Composition of the cross-feature hooks (lib/core/widgets/product_hooks.dart),
/// added to the root ProviderScope by main(). Each hook exists only while
/// the signed-in user may edit products (G7).
final List<Override> appHookOverrides = [
  productCreatorProvider.overrideWith((ref) {
    final s = ref.watch(sessionProvider);
    if (s == null || !s.can(Perm.editProducts)) return null;
    return (context, {barcode, name}) => openProductEditor(context, barcode: barcode, name: name);
  }),
  productEditorProvider.overrideWith((ref) {
    final s = ref.watch(sessionProvider);
    if (s == null || !s.can(Perm.editProducts)) return null;
    return (context, product) => openProductEditor(context, product: product);
  }),
  // Printing a price tag changes nothing: anyone signed in may do it.
  priceLabelsProvider.overrideWith((ref) => ref.watch(sessionProvider) == null ? null : showPriceLabelsDialog),
  // So is printing the spec card.
  specCardProvider.overrideWith(
      (ref) => ref.watch(sessionProvider) == null ? null : (context, product) => showSpecCardDialog(context, [product])),
];
