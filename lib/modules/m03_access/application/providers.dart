// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/access_records.dart';
import '../domain/auth_service.dart';
import '../domain/permission_guard.dart';
import '../../../core/db/database.dart';
import 'package:drift/drift.dart';

export '../domain/access_records.dart' show StaffAccess;

final authServiceProvider = Provider((ref) => AuthService(ref.watch(databaseProvider)));

/// Active employees for the sign-in tiles (AUTH-12), by name.
final loginUsersProvider = StreamProvider<List<User>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.users)
        ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true))
        ..orderBy([(u) => OrderingTerm.asc(u.name)]))
      .watch();
});

/// Role, discount limit and PIN locks of every user (E5 G2a: the access
/// tables), by user id; re-emits when an assignment, a limit or a lock is
/// set or lifted.
final staffAccessProvider = StreamProvider<Map<String, StaffAccess>>((ref) {
  final db = ref.watch(databaseProvider);
  final records = AccessRecords(db);
  return db.customSelect('SELECT 1', readsFrom: records.readsFrom).watch().asyncMap((_) => records.all());
});

/// Approval grants of this database (UR §6.2, POS-13): the instance the
/// services' PermissionGuard consumes from.
final approvalServiceProvider = Provider((ref) => PermissionGuard.forDb(ref.watch(databaseProvider)).approvals);
