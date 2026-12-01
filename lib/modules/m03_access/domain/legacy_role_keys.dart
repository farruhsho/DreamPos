// UR §10.2: the v7 roles (Role/Perm, lib/core/permissions.dart) expressed as
// catalog keys. Since E5 G2a the computation lives in the core role model
// (lib/core/access/role_model.dart), shared with migration step M3; it is
// kept only to compare the v7 rights with the v8 roles (migration, I-M10,
// the session snapshot of OQ-P2).
export '../../../core/access/role_model.dart' show legacyAdapterGaps, legacyKeysOf, legacyKeysOfName;
