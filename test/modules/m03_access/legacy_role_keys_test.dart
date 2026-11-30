// E4: the UR §10.2 role -> keys adapter and the "no behaviour change" proof:
// for every role and every guarded command, the guard answers exactly what
// today's UI gate (Session.can(Perm) expressions) answers.
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/modules/m03_access/domain/legacy_role_keys.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

/// One guarded command (variant): the keys the service requires with v7
/// limits (all null except the discount, which is within the limit here)
/// and the literal UI expression that gates it today.
typedef Gate = ({String command, List<String> keys, bool Function(Role r) ui});

bool _can(Role r, Perm p) => r.can(p);

final List<Gate> gates = [
  // SaleService.checkout: POS route Perm.sell (routes.dart), payment_dialog.
  (command: 'checkout', keys: [PermKeys.posSell], ui: (r) => _can(r, Perm.sell)),
  (command: 'checkout debt', keys: [PermKeys.posSell, PermKeys.posSellDebt], ui: (r) => _can(r, Perm.sell)),
  (
    command: 'checkout manual discount within own limit',
    keys: [PermKeys.posSell, PermKeys.posDiscountManual],
    ui: (r) => _can(r, Perm.sell)
  ),
  // editPrice (pos_actions.dart, cart_panel.dart): Perm.editPrices.
  (command: 'checkout edited price', keys: [PermKeys.posPriceOverride], ui: (r) => _can(r, Perm.editPrices)),
  // approvalError (pos_dialogs.dart): approver needs Perm.applyDiscount.
  (
    command: 'discount approver',
    keys: [PermKeys.approvalsApprove, PermKeys.posDiscountManual],
    ui: (r) => _can(r, Perm.applyDiscount)
  ),
  // SaleService.returnItems: sale_detail.dart Perm.refund.
  (command: 'returnItems', keys: [PermKeys.posReturnReceipt], ui: (r) => _can(r, Perm.refund)),
  (
    command: 'returnItems other refund method',
    keys: [PermKeys.posReturnReceipt, PermKeys.posReturnMethodOverride],
    ui: (r) => _can(r, Perm.refund)
  ),
  // SaleService.voidSale: sale_detail.dart Perm.voidSale.
  (command: 'voidSale', keys: [PermKeys.posVoid], ui: (r) => _can(r, Perm.voidSale)),
  // ReceiptService.post: inventory route Perm.stockOps; PO receive under Perm.purchasing.
  (command: 'receipt post (stock)', keys: [PermKeys.stockReceive], ui: (r) => _can(r, Perm.stockOps)),
  (command: 'receipt post (purchasing)', keys: [PermKeys.stockReceive], ui: (r) => _can(r, Perm.purchasing)),
  (
    command: 'receipt post with new prices',
    keys: [PermKeys.stockReceive, PermKeys.catalogPriceEdit],
    ui: (r) => _can(r, Perm.stockOps) && _can(r, Perm.editPrices)
  ),
  (command: 'receipt reverse', keys: [PermKeys.stockReceiveReverse], ui: (r) => _can(r, Perm.stockOps)),
  // SupplierLedgerService: purchasing route; cash only with Perm.cashInOut.
  (command: 'supplier pay', keys: [PermKeys.purchasingPayment], ui: (r) => _can(r, Perm.purchasing)),
  (
    command: 'supplier pay cash',
    keys: [PermKeys.purchasingPayment, PermKeys.cashInOut],
    ui: (r) => _can(r, Perm.purchasing) && _can(r, Perm.cashInOut)
  ),
  (command: 'supplier payment cancel', keys: [PermKeys.purchasingPaymentCancel], ui: (r) => _can(r, Perm.purchasing)),
  (
    command: 'supplier cash payment cancel',
    keys: [PermKeys.purchasingPaymentCancel, PermKeys.cashInOut],
    ui: (r) => _can(r, Perm.purchasing) && _can(r, Perm.cashInOut)
  ),
  (
    command: 'supplier balance adjust',
    keys: [PermKeys.purchasingLedgerAdjust],
    ui: (r) => _can(r, Perm.purchasing) && _can(r, Perm.manageSettings)
  ),
  // StockService: inventory route Perm.stockOps; warranty replacement checkbox stockOps.
  (command: 'writeOff', keys: [PermKeys.stockWriteoff], ui: (r) => _can(r, Perm.stockOps)),
  (command: 'setStock', keys: [PermKeys.stockAdjust], ui: (r) => _can(r, Perm.stockOps)),
  (command: 'completeCount', keys: [PermKeys.stockCountPost], ui: (r) => _can(r, Perm.stockOps)),
  // GiftCardService: sellGiftCard Perm.sell; gift_card_detail Perm.voidSale.
  (command: 'gift card sell', keys: [PermKeys.giftCardsSell], ui: (r) => _can(r, Perm.sell)),
  (command: 'gift card void', keys: [PermKeys.giftCardsVoidSale], ui: (r) => _can(r, Perm.voidSale)),
  // CustomerService: customer_detail.dart canPay / canBonus.
  (
    command: 'payDebt',
    keys: [PermKeys.debtsPaymentAccept],
    ui: (r) => _can(r, Perm.manageDebts) || _can(r, Perm.sell)
  ),
  (command: 'adjustBonus', keys: [PermKeys.loyaltyBonusAdjust], ui: (r) => _can(r, Perm.managePromotions)),
  // ShiftService: Perm.openCloseShift; cash operations Perm.cashInOut.
  (command: 'shift open', keys: [PermKeys.shiftOpen], ui: (r) => _can(r, Perm.openCloseShift)),
  (command: 'shift close', keys: [PermKeys.shiftClose], ui: (r) => _can(r, Perm.openCloseShift)),
  (
    command: 'shift close with collection',
    keys: [PermKeys.shiftClose, PermKeys.cashCollection],
    ui: (r) => _can(r, Perm.openCloseShift)
  ),
  (command: 'cash pay_in / pay_out', keys: [PermKeys.cashInOut], ui: (r) => _can(r, Perm.cashInOut)),
  (command: 'cash expense', keys: [PermKeys.cashExpense], ui: (r) => _can(r, Perm.cashInOut)),
  (command: 'cash collection', keys: [PermKeys.cashCollection], ui: (r) => _can(r, Perm.cashInOut)),
];

EffectivePermissions _of(Role r, Set<String> keys) => EffectivePermissions(
    userId: r.name, name: r.name, exists: true, active: true, role: r.name, keys: keys, limits: const {});

void main() {
  test('every adapter key is a catalog key; owner holds the whole catalog', () {
    final catalog = {...PermKeys.all, ...PermKeys.self};
    for (final r in Role.values) {
      expect(catalog.containsAll(legacyKeysOf(r)), isTrue, reason: r.name);
      expect(legacyKeysOf(r).containsAll(PermKeys.self), isTrue, reason: '${r.name}: self.*');
    }
    expect(legacyKeysOf(Role.owner), catalog);
    expect(legacyKeysOf(Role.owner).containsAll(legacyKeysOf(Role.admin)), isTrue);
    // admin = union of mapped keys: no owner-only key.
    final ownerOnly = {for (final s in PermissionCatalog.all) if (s.ownerOnly) s.key};
    expect(legacyKeysOf(Role.admin).intersection(ownerOnly), isEmpty);
  });

  test('each role holds exactly the UR §10.2 rows of its Perms (+ conditional rows, + gap G1)', () {
    for (final r in Role.values.where((r) => r != Role.owner)) {
      final perms = {for (final p in Perm.values) if (r.can(p)) p.name};
      final expected = <String>{
        ...PermKeys.self,
        for (final p in perms) ...?LegacyPermMap.byPerm[p],
        for (final c in LegacyPermMap.conditional)
          if (c.allOf.every(perms.contains)) ...c.keys,
        if (r.can(Perm.editCustomers)) PermKeys.customersDiscountEdit,
      };
      expect(legacyKeysOf(r), expected, reason: r.name);
    }
    expect(legacyKeysOfName('no-such-role'), legacyKeysOf(Role.cashier));
  });

  test('UR §10.2 table covers every v7 Perm', () {
    for (final p in Perm.values) {
      expect(LegacyPermMap.byPerm[p.name], isNotEmpty, reason: p.name);
    }
  });

  // UI-gate equivalence: the guard answers what today's UI answers, for every
  // role and every command. A role gaining or losing a command fails here.
  final guard = PermissionGuard(memoryDb());
  for (final g in gates) {
    test('UI gate == guard: ${g.command}', () {
      for (final r in Role.values) {
        final p = _of(r, guard.resolver.keysOfRole(r.name));
        final allowed = g.keys.every((k) => guard.check(p, k) is Allowed);
        expect(allowed, g.ui(r), reason: '${r.name}: ${g.command} (${g.keys.join(', ')})');
      }
    });
  }

  test('closing a shift with a collection is neutral: every role with openCloseShift has cashInOut', () {
    for (final r in Role.values) {
      if (r.can(Perm.openCloseShift)) expect(r.can(Perm.cashInOut), isTrue, reason: r.name);
    }
  });

  test('§3.26 dependencies of each role: holes are listed (OQ-P12), none of a guarded command', () {
    final specs = {for (final s in PermissionCatalog.all) s.key: s};
    final commandKeys = {for (final g in gates) ...g.keys};
    for (final r in Role.values) {
      final keys = legacyKeysOf(r);
      final holes = <String>{
        for (final k in keys)
          for (final dep in specs[k]?.requires ?? const <String>[])
            if (!keys.contains(dep)) '$k -> $dep',
      };
      final inCommands = holes.where((h) => commandKeys.contains(h.split(' -> ').first)).toList();
      expect(inCommands, isEmpty, reason: '${r.name}: $inCommands');
      expect(holes, knownHoles[r] ?? const <String>{}, reason: r.name);
    }
  });
}

/// Keys of the §10.2 table whose §3.26 dependency the same role lacks
/// (OQ-P12: the adapter is not widened silently; none is used by a v7 service).
const Map<Role, Set<String>> knownHoles = {};
