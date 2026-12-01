// Pure parts of the UR §2.6 decision: limit comparison, display names and the
// typed refusal. Shared by PermissionGuard and ApprovalService.
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/errors.dart';
import '../../../l10n/l10n.dart';
import 'permission_resolver.dart';

/// Tolerance of percent limits: the same `> limit + 0.01` as the manual
/// discount check before E4 (sale_service.dart).
const double kPercentTolerance = 0.01;

/// A refusal of the guard: a [BusinessException] whose [code] is a registry
/// error key (no_permission, approval_required, approver_self, …).
class AccessDeniedException extends BusinessException {
  AccessDeniedException(super.message, {required String code, required this.key, super.details}) : super(code: code);

  /// The permission key the command needed.
  final String key;
}

/// One basis of an approval: the key the actor lacks or is over the limit of,
/// for one operation (RET-08: a document may need several).
final class ApprovalBasis {
  const ApprovalBasis(this.key, {required this.docType, this.docId, this.values = const {}});
  final String key;
  final String docType;

  /// Null for a document that does not exist yet (a sale being checked out).
  final String? docId;

  /// Limit parameter → value that is approved (the grant covers up to it).
  final Map<String, Object> values;

  @override
  String toString() => 'ApprovalBasis($key $docType:$docId $values)';
}

/// `approval_required` with every basis the command lacks a grant for
/// (UR §6.2, RET-08): a command that needs several approvals refuses once,
/// so the approver enters the PIN once for all of them (POS-13).
/// [reasons] holds one text per basis, in the order of [bases].
class ApprovalRequiredException extends AccessDeniedException {
  ApprovalRequiredException(this.bases, this.reasons)
      : assert(bases.isNotEmpty && bases.length == reasons.length),
        super(reasons.join('\n'), code: ErrorCodes.approvalRequired, key: bases.first.key);

  final List<ApprovalBasis> bases;
  final List<String> reasons;
}

/// One limit parameter that a requested value exceeds.
typedef LimitViolation = ({String param, Object limit, Object requested});

/// First parameter of [key] whose limit in [p] is below the requested value
/// in [values]; null when every value is within its limit (null = no limit).
LimitViolation? firstOverLimit(EffectivePermissions p, String key, Map<String, Object> values) {
  for (final e in values.entries) {
    final limit = p.limit(key, e.key);
    if (limit == null) continue;
    if (exceeds(e.key, limit, e.value)) return (param: e.key, limit: limit, requested: e.value);
  }
  return null;
}

/// Whether [requested] is over [limit] for parameter [param] (UR §2.5):
/// booleans (`allow_increase`) refuse `true` when the limit is `false`;
/// percents use [kPercentTolerance]; money and counts compare exactly.
bool exceeds(String param, Object limit, Object requested) {
  if (limit is bool || requested is bool) return requested == true && limit == false;
  final l = (limit as num).toDouble();
  final r = (requested as num).toDouble();
  return param.endsWith('_pct') ? r > l + kPercentTolerance : r > l;
}

/// Display form of a limit value of [param].
String formatLimit(String param, Object v) {
  if (v is bool) return v ? '✓' : '—'; // l10n-ignore: symbols
  final n = v as num;
  if (param.endsWith('_pct')) return n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);
  if (param.endsWith('_months')) return '${n.round()}';
  return Money.format(n.round());
}

/// Name of [key] the user knows: the label of the v7 `Perm` that grants it
/// (the same label as the ПР‑211 «Нужно право «…»» reason), else the key.
String permissionDisplayName(String key, [AppLocalizations? l]) {
  for (final p in _displayOrder) {
    if ((LegacyPermMap.byPerm[p.name] ?? const []).contains(key)) return permLabel(p, l);
  }
  for (final c in LegacyPermMap.conditional) {
    if (c.keys.contains(key)) {
      return permLabel(Perm.values.firstWhere((p) => p.name == c.allOf.last), l);
    }
  }
  if (key == PermKeys.customersDiscountEdit) return permLabel(Perm.editCustomers, l);
  return key;
}

// Perms with narrow rows first, so `approvals.approve` reads «Скидки» and not
// a broad row that happens to contain the key.
const _displayOrder = [
  Perm.applyDiscount,
  Perm.voidSale,
  Perm.refund,
  Perm.openCloseShift,
  Perm.cashInOut,
  Perm.editPrices,
  Perm.viewCost,
  Perm.stockOps,
  Perm.purchasing,
  Perm.manageDebts,
  Perm.managePromotions,
  Perm.editCustomers,
  Perm.manageStaff,
  Perm.manageSettings,
  Perm.viewAudit,
  Perm.viewAllShifts,
  Perm.viewReports,
  Perm.editProducts,
  Perm.viewCustomers,
  Perm.viewProducts,
  Perm.sell,
];

AccessDeniedException noPermission(String key) => AccessDeniedException(
    L.current.errNoPermission(permissionDisplayName(key)),
    code: ErrorCodes.noPermission,
    key: key);

AccessDeniedException userInactive(String key) =>
    AccessDeniedException(L.current.errUserInactive, code: ErrorCodes.userInactive, key: key);
