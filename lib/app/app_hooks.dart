import 'package:flutter_riverpod/misc.dart' show Override;

import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/widgets/product_hooks.dart';
import '../features/catalog/phone_specs_ui.dart' show phoneSpecLabelSets, phoneSpecParts;
import '../features/catalog/price_labels.dart' show showPriceLabelsDialog;
import '../features/catalog/product_editor.dart' show openProductEditor;
import '../features/catalog/spec_card_dialog.dart' show showSpecCardDialog;
import '../features/stock/imei_add.dart' show showAddImeiDialog;
import '../features/stock/imei_capture.dart' show askImeiAtReceipt, askImeiAtSale, scanImeiAtSale;
import '../features/stock/imei_card.dart' show openImeiCard, openImeiLookup;
import '../l10n/l10n.dart';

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
  // A phone's name read by the catalog's chips (every UI language): the
  // till and the receipt form offer «Сканируйте IMEI» for phones.
  phoneNameReaderProvider.overrideWithValue((name) {
    final l = L.current;
    return phoneSpecParts(name, phoneSpecLabelSets(l), l);
  }),
  // The IMEI screens of phone shops (lib/features/stock/imei_*.dart) for the
  // catalog, the till and the sales journal; each checks its own rights.
  imeiHooksProvider.overrideWith((ref) {
    if (ref.watch(sessionProvider) == null) return null;
    return ImeiHooks(
      openCard: openImeiCard,
      openLookup: (context, {query}) => openImeiLookup(context, query: query),
      addToStock: showAddImeiDialog,
      askAtSale: askImeiAtSale,
      scanAtSale: scanImeiAtSale,
      askAtReceipt: askImeiAtReceipt,
    );
  }),
];
