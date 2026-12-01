// Shifts and cash (DATABASE_SCHEMA part 2 §5.2, Appendix Б.1; M14).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// E5 G6: `shifts` in its v8 shape (ONE rebuild, migration step 5), the set H
// and the accounts of `cash_movements` (ADD COLUMN, step 7), and the new
// (empty) counts, handovers and shortage assignments.
import 'package:drift/drift.dart';

import 'access.dart';
import 'common.dart';
import 'finance.dart';
import 'stock.dart' show DocHeaderColumns;
import 'tenancy.dart';

/// Cash register shift (DB §5.2.1; set H, counter `shift`). status: open |
/// closed (closing = posting: `posted_at/by` = `closed_at/by`).
class Shifts extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().references(Registers, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get docDate => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get postedAt => dateTime().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get createdBy => text().nullable().references(Users, #id)();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get replacesDocId => text().nullable()();
  TextColumn get sourceDocType => text().nullable()();
  TextColumn get sourceDocId => text().nullable()();
  TextColumn get approvalRequestId => text().nullable().references(ApprovalRequests, #id)();
  TextColumn get currencyCode => text()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  TextColumn get linesRev => text().nullable()();
  TextColumn get note => text().nullable()();

  /// The primary cash account of the register (base currency).
  TextColumn get cashAccountId => text().references(FinanceAccounts, #id)();
  TextColumn get openedBy => text().references(Users, #id)();
  TextColumn get closedBy => text().nullable().references(Users, #id)();
  DateTimeColumn get openedAt => dateTime()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get openingCash => integer().withDefault(const Constant(0))();

  /// Balance of the cash account at the open (written from E5 G9b, Р-37).
  IntColumn get openingExpected => integer().withDefault(const Constant(0))();
  IntColumn get openingDifference => integer().withDefault(const Constant(0))();
  IntColumn get expectedCash => integer().nullable()();
  IntColumn get countedCash => integer().nullable()();

  /// `counted_cash − expected_cash` of a closed shift.
  IntColumn get cashDifference => integer().nullable()();

  /// none | pnl | employee (reference only, DB §5.2.1).
  TextColumn get overShortDisposition => text().withDefault(const Constant('pnl'))();
  TextColumn get overShortEmployeeId => text().nullable().references(Users, #id)();

  /// none | open | assigned | accepted_pnl
  TextColumn get discrepancyStatus => text().withDefault(const Constant('none'))();

  /// none | accepted | pending_approval | rejected
  TextColumn get discrepancyApprovalStatus => text().withDefault(const Constant('none'))();

  /// `approval_requests` (soft reference).
  TextColumn get discrepancyApprovalId => text().nullable()();
  BoolColumn get blindClose => boolean().withDefault(const Constant(false))();
  IntColumn get collectedAtClose => integer().withDefault(const Constant(0))();
  TextColumn get fiscalShiftNo => text().nullable()();

  /// not_required | pending | done | failed
  TextColumn get fiscalZStatus => text().withDefault(const Constant('not_required'))();
  DateTimeColumn get fiscalZAt => dateTime().nullable()();
}

/// Cash count of a shift per currency (DB §5.2.2; empty in E5).
class ShiftCashCounts extends Table with SyncColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();

  /// open | close
  TextColumn get phase => text()();
  IntColumn get lineNo => integer()();
  TextColumn get accountId => text().references(FinanceAccounts, #id)();
  TextColumn get currencyCode => text()();
  IntColumn get expected => integer()();
  IntColumn get counted => integer()();
  IntColumn get difference => integer()();
  TextColumn get denominationsJson => text().nullable()();
  TextColumn get countedBy => text().references(Users, #id)();
}

/// Cash in/out of a shift (DB §5.2.3). kind: pay_in | pay_out | expense |
/// collection. status: posted | voided. The v8 columns are added to the v7
/// table (number from counter `cash_op` by the series of the shift's device
/// code; accounts and article, migration step 7).
class CashMovements extends Table with SyncColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()(); // positive; sign derived from kind
  TextColumn get reason => text().nullable()();
  TextColumn get expenseCategory => text().nullable()();
  TextColumn get userId => text().nullable()();

  // v8 (set H)
  IntColumn get number => integer().nullable()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get docDate => dateTime().nullable()();
  TextColumn get businessDate => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  DateTimeColumn get postedAt => dateTime().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get createdBy => text().nullable().references(Users, #id)();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get replacesDocId => text().nullable()();
  TextColumn get sourceDocType => text().nullable()();
  TextColumn get sourceDocId => text().nullable()();
  TextColumn get approvalRequestId => text().nullable().references(ApprovalRequests, #id)();
  TextColumn get currencyCode => text().nullable()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  TextColumn get linesRev => text().nullable()();
  TextColumn get note => text().nullable()();

  // v8 (accounts, DB §5.2.3)
  TextColumn get accountId => text().nullable().references(FinanceAccounts, #id)();
  TextColumn get counterAccountId => text().nullable().references(FinanceAccounts, #id)();
  TextColumn get transferId => text().nullable().references(CashTransfers, #id)();
  TextColumn get glAccountId => text().nullable().references(GlAccounts, #id)();
  TextColumn get counterpartyType => text().withDefault(const Constant('none'))();
  TextColumn get counterpartyId => text().nullable()();
  IntColumn get amountBase => integer().withDefault(const Constant(0))();
  DateTimeColumn get voidedAt => dateTime().nullable()();
  TextColumn get voidedBy => text().nullable().references(Users, #id)();
  TextColumn get voidReason => text().nullable()();
}

/// Handover of a shift without closing it (Appendix Б.1; set H, counter
/// `handover`). Empty in E5.
class ShiftHandovers extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get fromUserId => text().references(Users, #id)();
  TextColumn get toUserId => text().references(Users, #id)();
  IntColumn get expectedCash => integer()();
  IntColumn get countedCash => integer()();
  IntColumn get difference => integer()();
  DateTimeColumn get at => dateTime()();
  TextColumn get denominationsJson => text().nullable()();
}

/// A shift shortage assigned to an employee (Appendix Б.1; set H, counter
/// `shortage_assign`). source: close | handover | open_diff. Empty in E5.
class ShiftShortageAssignments extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get userId => text().references(Users, #id)();
  IntColumn get amount => integer()();
  TextColumn get reason => text()();
  TextColumn get approvedBy => text().nullable().references(Users, #id)();
  TextColumn get source => text()();
  IntColumn get sourceLineNo => integer()();
  IntColumn get seq => integer()();
}
