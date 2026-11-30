// Return by receipt through the posting engine (plan_engine §12.2; doc_type
// `returns`, owned by M09). `SaleService.returnItems` (M08) posts it through
// the registry (lib/app/posting_setup.dart): MM §8.2 lets M09 call M08, not
// the other way round.
//
// v7 fidelity (plan_engine §4.2): [ReturnPoster.load] reads and checks in
// the order the service always did — key, sale, status, return period,
// lines, the amount limit and the refund-method override, then the refund
// method rules (customer for debt/bonus, a shift for cash). Those last
// rules used to run after the item and stock writes; nothing those writes
// do can fail or change what the rules read, so checking them first gives
// the same refusals and, on success, the same rows. The plan keeps today's
// write order ([PlanOrder.asWritten]): per line `sale_items.returned_qty` and
// the restock, header, lines, the sale's refunded total and status, customer
// ledger rows and caches, `sale.return` audit.
import 'dart:math';

import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/events/event_names.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/errors.dart';
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/reversal.dart';
import '../../../l10n/l10n.dart';
import '../../m03_access/domain/permission_guard.dart';
import '../../m06_stock/domain/stock_ledger_writer.dart';
import '../../m08_pos/domain/sale_caches.dart';
import '../../m08_pos/domain/sale_service.dart' show ReturnCommand;
import '../../m12_credit/domain/customer_ledger_writer.dart';

/// One line of a return with its refund amount.
final class ReturnLineState {
  const ReturnLineState(this.id, this.item, this.qty, this.amount);
  final String id;
  final SaleItem item;
  final double qty;
  final int amount;
}

/// What [ReturnPoster.load] read and checked.
final class ReturnState {
  const ReturnState({
    required this.returnId,
    required this.sale,
    required this.items,
    required this.lines,
    required this.total,
    required this.customer,
    required this.deviceCode,
  });
  final String returnId;
  final Sale sale;
  final List<SaleItem> items;
  final List<ReturnLineState> lines;
  final int total;
  final Customer? customer;
  final String? deviceCode;
}

final class ReturnPoster extends DocumentPoster<ReturnCommand, ReturnState, Return> {
  const ReturnPoster();

  @override
  String get docType => DocTypes.returns;

  /// A repeat (same command id = return id) returns the stored return; the
  /// id of a return of another author or sale is `already_posted`.
  @override
  Future<Return?> findExisting(ReturnCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final ret = await (run.db.select(run.db.returns)..where((r) => r.id.equals(id))).getSingleOrNull();
    if (ret == null) return null;
    if (ret.userId != cmd.userId || ret.saleId != cmd.saleId) throw alreadyPostedByOther();
    return ret;
  }

  /// The key first (UR §11.2 p.1); the amount limit and a grant are checked
  /// in [load], once the refund total is known.
  @override
  Future<GuardRequirement> requirement(ReturnCommand cmd, PostingRun run) async => const GuardRequirement(
      docType: DocTypes.returns, permissions: [PermissionNeed.keyOnly(PermKeys.posReturnReceipt)]);

  /// Sum actually refunded for a sale line (all registers' returns).
  Future<int> _refundedOf(AppDatabase db, String saleItemId) async => (await db.customSelect(
          'SELECT COALESCE(SUM(amount), 0) AS s FROM return_items WHERE sale_item_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(saleItemId)]).getSingle())
      .read<int>('s');

  @override
  Future<ReturnState> load(ReturnCommand cmd, PostingRun run) async {
    final db = run.db;
    final guard = PermissionGuard.forDb(db);
    final saleId = cmd.saleId;
    final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (sale == null) throw BusinessException(L.current.errSaleNotFound);
    if (sale.status == 'voided' || sale.status == 'returned') {
      throw BusinessException(L.current.errFullyReturned);
    }
    final days = int.tryParse(await db.getSetting('return_days') ?? '') ?? 14;
    if (days > 0 && cmd.at.difference(sale.createdAt).inDays > days) {
      throw BusinessException(L.current.errReturnPeriodExpired('$days'));
    }
    final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).get();
    final byId = {for (final i in items) i.id: i};

    var total = 0;
    final lines = <ReturnLineState>[];
    for (final l in cmd.lines) {
      final it = byId[l.saleItemId];
      if (it == null) throw BusinessException(L.current.errLineNotInSale);
      final available = Qty.round(it.qty - it.returnedQty);
      if (l.qty > available + 1e-9) {
        throw BusinessException(L.current.errReturnQtyExceeded(it.productName, Qty.format(available)));
      }
      final isLast = (available - l.qty).abs() < 1e-9;
      // What was really refunded for this line so far (each earlier partial
      // return was rounded on its own): the cumulative amount is
      // round(total × returned / qty), so the sum never drifts and the last
      // unit returns exactly the rest of the line total.
      final alreadyRefunded = await _refundedOf(db, it.id);
      final cumulative = isLast ? it.total : (it.total * (it.returnedQty + l.qty) / it.qty).round();
      final amount = max(0, min(it.total - alreadyRefunded, cumulative - alreadyRefunded));
      total += amount;
      lines.add(ReturnLineState(newId(), it, l.qty, amount));
    }

    // validate refund method against what was paid
    final payments = await (db.select(db.salePayments)..where((p) => p.saleId.equals(saleId))).get();
    final paidBy = <String, int>{};
    for (final p in payments) {
      paidBy[p.method] = (paidBy[p.method] ?? 0) + p.amount;
    }

    // Permissions with the values (cumulative per sale, UR §2.5 p.6: every
    // earlier return of this sale counts) and the refund-method override.
    await guard.require(run.ctx, PermKeys.posReturnReceipt,
        values: {'max_amount': sale.refundedTotal + total}, docType: DocTypes.returns, docId: saleId);
    if (!paidBy.containsKey(cmd.refundMethod)) {
      await guard.require(run.ctx, PermKeys.posReturnMethodOverride, docType: DocTypes.returns, docId: saleId);
    }

    Customer? customer;
    if (sale.customerId != null) {
      customer = await (db.select(db.customers)..where((c) => c.id.equals(sale.customerId!))).getSingleOrNull();
    }
    if (cmd.refundMethod == 'debt' || cmd.refundMethod == 'bonus') {
      if (customer == null) throw BusinessException(L.current.errSaleNoCustomer);
    }
    // money back out of the till requires an open shift
    if (cmd.refundMethod == 'cash' && cmd.shiftId == null) {
      throw BusinessException(L.current.errOpenShiftForCashRefund);
    }
    return ReturnState(
      returnId: run.ctx.commandId ?? newId(),
      sale: sale,
      items: items,
      lines: lines,
      total: total,
      customer: customer,
      deviceCode: await db.deviceCode(),
    );
  }

  @override
  Future<Map<String, int>> allocateNumbers(ReturnCommand cmd, ReturnState state, PostingRun run) async =>
      {'return': await run.db.nextNumber('return')};

  @override
  PostingPlan plan(ReturnCommand cmd, ReturnState s, Map<String, int> numbers, PostingRun run) {
    final at = cmd.at;
    final sale = s.sale;
    final returnId = s.returnId;
    final number = numbers['return']!;
    // returned_qty after this return: the last line of an item wins (each
    // line adds its qty to the stored value, as the item rows are written).
    final returnedAfter = <String, double>{
      for (final l in s.lines) l.item.id: Qty.round(l.item.returnedQty + l.qty),
    };
    final fully = s.items.every((i) => (i.qty - (returnedAfter[i.id] ?? i.returnedQty)).abs() < 1e-9);
    final steps = <Object>[
      for (var i = 0; i < s.lines.length; i++) ...[
        SaleCacheEffects.saleItem(
          docType: DocTypes.returns,
          docId: returnId,
          saleItemId: s.lines[i].item.id,
          values: SaleItemsCompanion(
              returnedQty: Value(Qty.round(s.lines[i].item.returnedQty + s.lines[i].qty)), updatedAt: Value(at)),
        ),
        if (cmd.restock)
          StockEffects.move(
            docType: DocTypes.returns,
            docId: returnId,
            kind: StockEffectKinds.returnIn,
            lineRef: i + 1,
            productId: s.lines[i].item.productId,
            delta: s.lines[i].qty,
            type: 'return',
            refType: 'return',
            refId: returnId,
            userId: cmd.userId,
            unitCost: s.lines[i].item.unitCost,
            reason: cmd.reason,
          ),
      ],
      RowWrite('returns', returnId,
          values: ReturnsCompanion.insert(
            id: returnId,
            number: number,
            deviceCode: Value(s.deviceCode),
            saleId: sale.id,
            shiftId: Value(cmd.shiftId),
            userId: Value(cmd.userId),
            total: s.total,
            refundMethod: cmd.refundMethod,
            reason: Value(cmd.reason),
            restock: Value(cmd.restock),
            createdAt: Value(at),
            updatedAt: Value(at),
          )),
      for (final l in s.lines)
        RowWrite('return_items', l.id,
            phase: PlanPhase.lines,
            values: ReturnItemsCompanion.insert(
              id: l.id,
              returnId: returnId,
              saleItemId: l.item.id,
              productId: l.item.productId,
              qty: l.qty,
              amount: l.amount,
              createdAt: Value(at),
              updatedAt: Value(at),
            )),
      SaleCacheEffects.sale(
        docType: DocTypes.returns,
        docId: returnId,
        saleId: sale.id,
        values: SalesCompanion(
            refundedTotal: Value(sale.refundedTotal + s.total),
            status: Value(fully ? 'returned' : 'partially_returned'),
            updatedAt: Value(at)),
      ),
      ..._customerSteps(cmd, s, fully),
      AuditRecord(AuditCodes.saleReturn,
          userId: cmd.userId,
          entity: 'sale',
          entityId: sale.id,
          details: 'return #$number total=${s.total} method=${cmd.refundMethod}; ${cmd.reason}'),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.returnPosted,
          docType: DocTypes.returns, docId: returnId, payload: {'saleId': sale.id, 'total': s.total}),
      if (cmd.restock) DomainEvent(EventNames.stockMoved, docType: DocTypes.returns, docId: returnId),
    ]);
  }

  /// Refund to debt or bonus, the earned bonus clawed back in proportion,
  /// then the caches.
  List<Effect> _customerSteps(ReturnCommand cmd, ReturnState s, bool fully) {
    final customer = s.customer;
    if (customer == null) return const [];
    final sale = s.sale;
    final total = s.total;
    var debt = customer.debtBalance;
    var bonus = customer.bonusBalance;
    // [effectKind]: the registry kind of the effect key (DB §1.9: unique per
    // document), when the v7 row kind is shared by two rows of the return.
    Effect ledger(String kind, int amount, int after, {String? effectKind}) => CustomerEffects.ledger(
          docType: DocTypes.returns,
          docId: s.returnId,
          kind: effectKind ?? kind,
          row: CustomerLedgerCompanion(
            // id: given by the writer (RowIdPolicy)
            customerId: Value(customer.id),
            kind: Value(kind),
            amount: Value(amount),
            balanceAfter: Value(after),
            refType: const Value('return'),
            refId: Value(s.returnId),
            userId: Value(cmd.userId),
            shiftId: Value(cmd.shiftId),
            createdAt: Value(cmd.at),
            updatedAt: Value(cmd.at),
          ),
        );
    final out = <Effect>[];
    if (cmd.refundMethod == 'debt') {
      debt -= total;
      out.add(ledger(CustomerLedgerKinds.debtAdjust, -total, debt));
    } else if (cmd.refundMethod == 'bonus') {
      bonus += total;
      out.add(ledger(CustomerLedgerKinds.bonusAdjust, total, bonus, effectKind: CustomerLedgerKinds.bonusRefund));
    }
    // claw back bonus earned proportionally
    if (sale.bonusEarned > 0 && sale.total > 0) {
      final claw = fully
          ? sale.bonusEarned - (sale.bonusEarned * sale.refundedTotal / sale.total).round()
          : (sale.bonusEarned * total / sale.total).round();
      final c = min(claw, max(0, bonus));
      if (c > 0) {
        bonus -= c;
        out.add(ledger(CustomerLedgerKinds.bonusAdjust, -c, bonus, effectKind: CustomerLedgerKinds.bonusClawback));
      }
    }
    out.add(CustomerEffects.caches(
      docType: DocTypes.returns,
      docId: s.returnId,
      customerId: customer.id,
      values: CustomersCompanion(
          debtBalance: Value(debt),
          bonusBalance: Value(bonus),
          totalSpent: Value(max(0, customer.totalSpent - total)),
          updatedAt: Value(cmd.at)),
    ));
    return out;
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async {
    final db = run.db;
    switch (row.table) {
      case 'returns':
        await db.into(db.returns).insert(row.values! as ReturnsCompanion);
      case 'return_items':
        await db.into(db.returnItems).insert(row.values! as ReturnItemsCompanion);
      default:
        throw StateError('$row: not a row of a return');
    }
  }

  @override
  Future<Return> result(ReturnCommand cmd, ReturnState s, PostingPlan plan, PostingRun run) async {
    await run.db.markDirty('returns', s.returnId);
    return (run.db.select(run.db.returns)..where((r) => r.id.equals(s.returnId))).getSingle();
  }
}
