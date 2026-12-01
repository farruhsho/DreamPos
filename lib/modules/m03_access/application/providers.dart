// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/auth_service.dart';
import '../domain/permission_guard.dart';
import '../../../core/db/database.dart';
import 'package:drift/drift.dart';

final authServiceProvider = Provider((ref) => AuthService(ref.watch(databaseProvider)));

/// Active employees for the sign-in tiles (AUTH-12), by name; re-emits when a
/// lock is set or lifted.
final loginUsersProvider = StreamProvider<List<User>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.users)
        ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true))
        ..orderBy([(u) => OrderingTerm.asc(u.name)]))
      .watch();
});

/// Approval grants of this database (UR §6.2, POS-13): the instance the
/// services' PermissionGuard consumes from.
final approvalServiceProvider = Provider((ref) => PermissionGuard.forDb(ref.watch(databaseProvider)).approvals);
