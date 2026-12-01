// Sync conflicts of the sync screen (SCR-SET-33; DB §5.10.7, SA ПР-110;
// E5 G2b): the owner of `sync_conflicts` changes their status
// (`open` < `acknowledged` < `resolved` = `dismissed`); the change is a person
// edit of a synced row (LWW with the other registers).
import 'package:drift/drift.dart';

import '../../../core/db/conflict_writer.dart' show ConflictStatus;
import '../../../core/db/database.dart';
import '../../../core/registries/permission_catalog.g.dart' show PermKeys;
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/posting_guard.dart';

final class ConflictService {
  ConflictService(this.db, this.guard);

  final AppDatabase db;
  final PostingGuard guard;

  /// Marks the open (or acknowledged) conflicts [ids] resolved by the actor
  /// of [ctx] (right `sync.conflicts.resolve`). Returns the rows changed.
  Future<int> resolve(CommandContext ctx, Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return 0;
    await guard.requireKey(ctx, PermKeys.syncConflictsResolve);
    final now = (ctx.now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    return db.transaction(() async {
      var n = 0;
      for (var i = 0; i < list.length; i += 500) {
        final part = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
        n += await db.customUpdate(
          'UPDATE sync_conflicts SET status = ?, resolved_by = ?, resolved_at = ?, updated_at = ? '
          'WHERE id IN (${List.filled(part.length, '?').join(', ')}) AND status IN (?, ?)',
          variables: [
            Variable.withString(ConflictStatus.resolved),
            Variable(ctx.actor.userId),
            Variable.withInt(now),
            Variable.withInt(now),
            for (final id in part) Variable.withString(id),
            Variable.withString(ConflictStatus.open),
            Variable.withString(ConflictStatus.acknowledged),
          ],
          updates: {db.syncConflicts},
        );
      }
      return n;
    });
  }
}

extension SyncConflictState on SyncConflict {
  /// Still needs attention (`open` or `acknowledged`).
  bool get isActive => ConflictStatus.active.contains(status);
}
