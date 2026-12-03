// E4, MM §8.3: applying synchronised rows is not a command, so the guard is
// not consulted on replay. A receiving register whose guard refuses every
// key still applies a sale, a return and a void made on another register.
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/sync/sync_harness.dart';
import '../../support/fake_sync_server.dart';
import '../../support/catalog_builders.dart';

/// Refuses everything and counts how often it was asked.
final class _DenyAll implements PermissionResolver {
  int calls = 0;
  @override
  Future<EffectivePermissions> resolve(String userId, {String branchId = kSingleBranchId}) async {
    calls++;
    return EffectivePermissions(
        userId: userId, name: userId, exists: true, active: false, role: null, keys: const {}, limits: const {});
  }

  @override
  Set<String> keysOfRole(String role) => const {};
}

void main() {
  test('sync apply runs no permission check (replayed facts were checked where they happened)', () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final ds = await cluster(2, server: server);
    final a = ds[0], b = ds[1];
    try {
      final deny = _DenyAll();
      PermissionGuard.install(b.db, PermissionGuard(b.db, resolver: deny));

      final p = await a.product('Чай', qty: 10);
      final s1 = await a.sell(p.id, 2);
      final s2 = await a.sell(p.id, 1);
      final item = (await (a.db.select(a.db.saleItems)..where((i) => i.saleId.equals(s1.sale.id))).get()).single;
      await a.sales.returnItems(
          saleId: s1.sale.id,
          lines: [ReturnLineInput(item.id, 1)],
          refundMethod: 'cash',
          userId: a.userId,
          shiftId: a.shift!.id);
      await a.sales.voidSale(s2.sale.id, userId: a.userId, reason: 'ошибка', shiftId: a.shift!.id);
      await syncAll(ds);

      expect(deny.calls, 0);
      final onB = await (b.db.select(b.db.sales)..where((s) => s.id.equals(s2.sale.id))).getSingle();
      expect(onB.status, 'voided');
      expect((await stockOf(b.db, p.id)), 9);
      expect(await SyncAggregates.verifyAll(b.db), isEmpty);
    } finally {
      for (final d in ds) {
        await d.close();
      }
    }
  });
}
