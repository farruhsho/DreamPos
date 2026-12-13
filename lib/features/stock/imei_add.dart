// «Добавить IMEI» (phone shops): the IMEIs of phones that were already in
// stock before the shop recorded IMEIs (registered as `legacy_manual`; the
// stock does not change). Never more than the phones without an IMEI unless
// the user confirms (the domain still refuses it where negative stock is
// not allowed). Needs the right to receive goods (`stock.receive`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import 'imei_capture.dart';

/// True when the signed-in user may add IMEIs (receive goods).
bool canAddImei(WidgetRef ref) => ref.read(sessionProvider)?.can(Perm.purchasing) ?? false;

/// Opens «Добавить IMEI» for [p].
Future<void> showAddImeiDialog(BuildContext context, WidgetRef ref, Product p) async {
  final l = context.l10n;
  final a = await ref.read(imeiLookupProvider).availability(p.id);
  // the till's rule: the phones without an IMEI, more when some phones left
  // without an IMEI event (imeiRoom)
  final db = ref.read(databaseProvider);
  final fresh = await (db.select(db.products)..where((t) => t.id.equals(p.id))).getSingleOrNull() ?? p;
  final room = (await imeiRoom(db, fresh)).room;
  if (!context.mounted) return;
  var total = room == null ? 1 : room.floor();
  if (total < 1) {
    final ok = await confirm(
      context,
      title: l.imeiAddOverTitle,
      message: l.imeiAddOverMessage(p.name, '0'),
      ok: l.imeiAddTitle,
    );
    if (!ok || !context.mounted) return;
    total = 1;
  }
  final r = await showImeiCapture(
    context,
    title: l.imeiAddTitle,
    productName: p.name,
    productId: p.id,
    total: total,
    hint: [
      if (a.trackStock)
        l.imeiAddCounts(Qty.format(a.stock), '${a.trackedInStock}', Qty.format(a.untracked)),
      l.imeiAddHint,
    ].join('\n'),
    check: imeiStockCheck(ref, p.id, addToStock: true),
  );
  if (r == null || r.imeis.isEmpty || !context.mounted) return;
  final svc = ref.read(imeiServiceProvider);
  final userId = ref.read(sessionProvider)?.user.id;
  var added = 0;
  Object? error;
  for (final pair in r.imeis) {
    try {
      await svc.addToStock(productId: p.id, imei1: pair.imei1, imei2: pair.imei2, userId: userId);
      added++;
    } catch (e) {
      error = e;
      break;
    }
  }
  if (!context.mounted) return;
  if (error != null) {
    showError(context, error);
  } else {
    showSuccess(context, l.imeiAddDone('$added'));
  }
}
