// Composition root of the posting kernel (MM §8.3 «регистрации ядра»): the
// one place that hands module implementations to lib/domain/posting. Used by
// bootstrap.dart for the app and by test/flutter_test_config.dart for tests,
// so both run the same wiring.
import '../core/db/database.dart';
import '../core/db/invariants.dart';
import '../domain/posting/posting_guard.dart';
import '../domain/posting/flags.dart' show kPostingEk;
import '../domain/posting/posting_registry.dart';
import '../core/registries/effect_kinds.g.dart' show DocTypes;
import '../modules/m03_access/domain/permission_guard.dart';
import '../modules/m06_stock/domain/stock_ledger_writer.dart';
import '../modules/m07_purchasing/domain/supplier_ledger_writer.dart';
import '../modules/m08_pos/domain/sale_caches.dart';
import '../modules/m09_returns/domain/return_poster.dart';
import '../modules/m11_marketing/domain/gift_card_writer.dart';
import '../modules/m12_credit/domain/customer_ledger_writer.dart';
import '../modules/m13_finance/domain/money_ledger_writer.dart';
import '../modules/m14_shifts/domain/shift_drawer.dart';
import '../modules/m14_shifts/domain/shift_invariants.dart';

/// The posting registry of [db]: M03 PermissionGuard as the permission
/// guard (its transaction also restores approval grants consumed by a
/// failed command), the tariff/period/register stubs, the journal writers
/// of the document types posted through the engine (plan_engine §13.4: each
/// writer joins with the first document type that needs it) and the posters
/// a module reaches through the registry.
PostingRegistry registerPosting(AppDatabase db) {
  final permission = PermissionGuard.forDb(db);
  return PostingRegistry(
    guards: GuardChain(permission: permission),
    transaction: permission.transaction,
    writers: [
      const StockLedgerWriter(), // M06: stock_movements + stock_balances (E5 G4)
      // M13: money_movements + finance_accounts.balance (E5 G6; a v8 journal,
      // registered with build.posting_ek)
      if (kPostingEk) const MoneyLedgerWriter(),
      const GiftCardWriter(), // M11: gift_cards (v7: no gift_card_ledger)
      const CustomerLedgerWriter(), // M12: customer_ledger + M10 customers caches
      const SupplierLedgerWriter(), // M07: supplier_ledger + suppliers.balance
      const SaleCachesWriter(), // M08: sale_items.returned_qty, sales.refunded_total/status
    ],
    // M14: shift and expected cash for returns and voids (M08/M09 may not
    // import M14, MM §8.2; CANON §22 #2(г), POS-48).
    drawer: ShiftDrawerCash(db),
  )
    // M08 SaleService.returnItems posts the M09 return (MM §8.2: M09 → M08).
    ..registerPoster(DocTypes.returns, const ReturnPoster());
}

/// Invariants of modules (lib/core/db/invariants.dart cannot import them):
/// M14 I-2b (expected cash at close). Read-only checks; nothing runs them
/// at app start.
void registerInvariants() => Invariants.register(const ShiftCashInvariant());

/// Installs [registerPosting] as the registry factory and registers the
/// module invariants.
void installPosting() {
  PostingRegistry.defaultFactory = registerPosting;
  registerInvariants();
}
