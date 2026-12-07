// Multi-register sync engine (D-025, docs/specs/multi-register-sync.md §2, §3,
// §5, §6, §9, §10).
//
// * Order: pull, then push. A restored / copied file learns that its device
//   id was taken over (own changes it does not know) before it pushes
//   anything under that id, so only the copy moves to a new id/code.
// * Push: the unsynced `sync_outbox` rows (written by the SQLite triggers) are
//   collapsed per entity; for each one the CURRENT raw row is read and sent
//   (or `delete` when the row is gone) with a hybrid-logical-clock version.
//   Outbox rows are marked `synced_at` only after the server confirmed. The
//   change ids and versions of an unconfirmed batch are kept
//   (`sync_state.push_inflight`), so a retry after «server accepted, response
//   lost» re-sends the very same changes (idempotent on the server).
//   Pending parents of a pushed row go first (the current row may point at a
//   parent created after it).
// * Pull: pages of server changes in seq order, each applied in ONE
//   transaction with the triggers suppressed and FK checks deferred; the cursor
//   advances in the same transaction. A change whose parent has not arrived is
//   parked and retried with later pages. Last-writer-wins on (version, device
//   id), separately for a row's user part and its bookkeeping («stat») part
//   (`statColumns`); own changes go through the same rule (a newer own change
//   means a restored / copied file: new device id and code). A void is
//   sticky. Cached columns are never taken from the payload for an existing
//   row; the caches of everything touched are recomputed from the ledgers in
//   the same transaction (`SyncAggregates.recompute`).
// * Unique keys (barcode, customer card, gift code): the row with the lower
//   version loses the value; duplicate document numbers (restore/copy): the
//   newer gets a suffixed code. Business conflicts (negative stock / gift card
//   balance / bonus after recompute, void vs return, over-return) are accepted
//   but surfaced. All are written to `sync_conflicts` and a local notification.
// * Flows: sign in, create a store and upload everything, join a store
//   (refused for a database with business data), disconnect (keeps data and
//   device code). A demo database only connects to a `test` store.
// * Scheduler: every 30 s while configured and in the foreground, plus 3 s
//   after local writes; backoff 30 s → 5 min on errors. Never runs when sync is
//   not configured, off in tests unless enabled.
// * IMEI units / events (`imei_units`, `imei_events`, lib/core/db/imei_state.dart)
//   are rows like any other; a unit's status is a cache recomputed from its
//   events after every page, and a phone received or sold twice on two
//   registers offline is surfaced (`serial_double_receipt` /
//   `serial_double_sale`; judged on whole histories only: not while the
//   catch-up below is running, then once over every unit). A register
//   updated from 1.1.8 (which skipped them and moved its cursor past them)
//   catches up once, after the push ([SyncKeys.imeiCatchUp]); one that ran
//   an older build again (downgrade, restored backup) catches up again
//   ([SyncKeys.pullCursorSeen]).
// * Product photos (entity [productPhotoEntity], `lib/core/db/photo_sync.dart`)
//   travel in the same log: the photo store records the outbox entry, the
//   push re-encodes the photo (outside the push transaction, through
//   [SyncPhotoPort]) and batches are capped by payload bytes as well as by
//   count (rows and photos in separate batches; a failed photo push halves
//   the cap); a pulled photo goes through the same LWW and per-change
//   savepoint as a row and is written through the port (at most
//   [SyncService.photosPerApply] photos per apply transaction; a photo that
//   cannot be written here is skipped alone with a conflict). A pull that
//   fails on the network asks for a smaller page next time. A register
//   updated from a version without photo sync catches up once, after the
//   push and resumable (see [SyncKeys.photoCatchUp]).
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:sqlite3/common.dart' show SqliteException;
import 'package:uuid/uuid.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/db/aggregates.dart';
import '../../../core/db/imei_state.dart';
import '../../../core/db/photo_sync.dart';
import '../../../core/platform/secret_store.dart';
import '../../../core/platform/subscription.dart';
import 'conflict_text.dart';
import '../../../core/db/sync_tables.dart';
import 'transport.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/conflict_kinds.g.dart';

const _uuid = Uuid();

/// Keys of the local `sync_state` table used by the engine.
abstract final class SyncKeys {
  static const deviceId = 'device_id';
  static const hlc = 'hlc';
  static const pullCursor = 'pull_cursor';
  static const storeId = 'store_id';
  static const storeName = 'store_name';
  static const storeEnv = 'store_env';

  /// '1' while this database is connected to [storeId].
  static const connected = 'connected';

  /// Firebase project id and Web API key of the cloud (D-026). Device-local
  /// configuration: never synced (sync_state is not a synced table).
  static const projectId = 'fb_project_id';
  static const apiKey = 'fb_api_key';
  static const refreshToken = 'refresh_token';
  static const email = 'email';
  static const lastPushAt = 'last_push_at';
  static const lastPullAt = 'last_pull_at';
  static const lastSyncAt = 'last_sync_at';

  /// `SyncException.stored` of the last failed sync (the kind name, plus
  /// `.store` / `.account` for a block; cleared on success).
  static const lastError = 'last_error';
  static const pushInflight = 'push_inflight';

  /// '1' after joining a store until the first complete sync (then the
  /// device-local `setup_done` is set: users came from the cloud).
  static const joinPending = 'join_pending';

  /// '1' after «Отключиться от магазина» during an interrupted first join
  /// (R4): rows already pulled from that store (users included) stay, so
  /// only that store may be joined again and no local store is created on
  /// top. Cleared when a join completes.
  static const joinAborted = 'join_aborted';

  /// R5a: when renaming the store in the cloud last failed (epoch ms) and
  /// for which name (`<ms>|<name>`): retried after [storeRenameRetry] or
  /// at once for another name.
  static const storeRenameFailed = 'store_rename_failed';

  /// R5a: the `store_name` setting this register last matched with the
  /// cloud (written at connect, at the end of a join's first download and
  /// after each accepted rename). Only a setting that differs from it is a
  /// rename: the name typed for the cloud store at creation is never
  /// overwritten by an older setting. Absent (a register connected by 1.0)
  /// = taken from the setting on the first sync, without a write.
  static const storeNameBase = 'store_name_base';

  /// R3: the store's subscription as last read from the cloud
  /// ([CachedSubscription.encode]: store id, document or none, when).
  /// Device-local; a failed read keeps it.
  static const subscription = 'sub_json';

  /// R3: when reading the subscription last failed (epoch ms): retried
  /// after [SyncService.subscriptionRetry].
  static const subscriptionFailedAt = 'sub_failed_at';

  /// Remote changes whose parent rows have not arrived yet (JSON list of
  /// [SyncChange.toJson]); retried with every later pull page.
  static const parked = 'parked';

  /// Store created on the server whose device registration did not finish
  /// (JSON `{id, name, env}`): a retry reuses it instead of creating a twin.
  static const pendingStore = 'pending_store';

  /// '1' when a pull applied a change of this device id newer than the
  /// local row (a restored / copied file) and the new device id/code is
  /// still owed. Written in the same transaction as that change, so a failed
  /// registration is retried on the next sync, before anything is pushed.
  static const reidentifyPending = 'reidentify_pending';

  /// Server clock − register clock in ms, and when it was measured (epoch
  /// ms): CANON §22.12 telemetry from the HTTP `Date` header.
  static const clockSkewMs = 'clock_skew_ms';
  static const clockSkewAt = 'clock_skew_at';

  /// R3: the latest time this database is known to have reached (epoch ms):
  /// the server time at each successful sync (overwrites: the server is the
  /// truth, so a clock that was wrong ahead heals), else the highest
  /// register time seen since (raised by [SyncService.refreshStatus]). The
  /// subscription is enforced at no earlier time than this, so setting the
  /// clock back while offline does not bring an expired subscription back.
  static const timeMark = 'time_mark';

  /// JSON list of the ids of the active users this database had when it
  /// joined a store (not a reconnect). They are deactivated once the store's
  /// users have been pulled (see `SyncService._retireJoinLocalUsers`).
  static const joinLocalUsers = 'join_local_users';

  /// '1' once the product photos of the store are known here. Registers
  /// released before photo sync skipped photo changes and moved their pull
  /// cursor past them, so the first sync of an updated register reads the
  /// photo changes of the whole log once ([EntityLogReader]), applies them
  /// (LWW) and then queues its own photos the store does not have yet.
  /// Set at once when a store is created or joined (the first full pull
  /// brings every photo). Device-local; kept by a disconnect.
  static const photoCatchUp = 'photo_catch_up';

  /// Where an interrupted read of the photo log continues (the page cursor
  /// of [EntityLogReader], the last change document applied): a failed or
  /// timed-out page never starts the catch-up from page 1 again.
  static const photoCatchUpAt = 'photo_catch_up_at';

  /// '1' once the photo log is read (or a pull from seq 0 brought every
  /// photo); only queuing this register's own photos is left, retried alone
  /// while they cannot be listed. Deleted when [photoCatchUp] is set.
  static const photoLogRead = 'photo_log_read';

  /// Changes asked per pull page and the byte cap of a push batch with
  /// photos, kept across restarts: a request that fails on the network (a
  /// slow link cannot carry a page of photos within the request timeout)
  /// makes the next one smaller, successful ones let it grow back.
  /// Device-local.
  static const pullPage = 'pull_page';
  static const pushBytes = 'push_bytes';

  /// '1' once the IMEI rows of the store are known here. 1.1.8 skipped
  /// `imei_units` / `imei_events` changes and moved its pull cursor past
  /// them, so the first sync of an updated register reads both entities of
  /// the whole log once ([EntityLogReader], units completely first, then
  /// events) and applies every page (LWW), without moving the pull cursor.
  /// Set at once after a pull from seq 0 (a store created, joined or
  /// reconnected: the full pull brings them). Device-local; kept by a
  /// disconnect.
  static const imeiCatchUp = 'imei_catch_up';

  /// Where an interrupted IMEI catch-up continues: `index|cursor` (the index
  /// in imeiTables and the entity's page cursor; an empty cursor = the
  /// entity's first page). Deleted when the catch-up is done.
  static const imeiCatchUpAt = 'imei_catch_up_at';

  /// The pull cursor as this build last wrote it. A build that does not
  /// know this key (1.1.8 after a downgrade, or a backup of this database
  /// restored on such a register) moves the cursor past IMEI and photo
  /// changes it skips: when the cursor is found elsewhere at the start of a
  /// sync, both catch-ups ([imeiCatchUp], [photoCatchUp]) run again.
  static const pullCursorSeen = 'pull_cursor_seen';
}

/// Payload key that says which parts of a row an upsert carries: `u` (person
/// edits), `s` (bookkeeping, see `statColumns`) or `us`. Absent = the whole
/// row. Not a column, so receivers that do not know it ignore it.
const syncPartsKey = '@parts';

/// Tables whose rows make a database «not empty» for joining an existing
/// store (spec §10). Users, registers and work sessions are not business data
/// (a fresh install may already have its owner); they are uploaded on join.
const businessDataTables = <String>[
  'categories',
  'products',
  'stock_movements',
  'customers',
  'customer_ledger',
  'suppliers',
  'purchase_orders',
  'supplier_payments',
  'goods_receipts',
  'supplier_ledger',
  'shifts',
  'cash_movements',
  'sales',
  'returns',
  'gift_cards',
  'gift_card_sales',
  'promotions',
  'inventory_counts',
  'warranty_claims',
];

/// Numbered documents: (device_code, number) identifies one document
/// (UNIQUE index for sales / gift card sales, a plain index for the others).
/// Two documents only share it after a restored backup or a copied file
/// (`SyncService._resolveNumber`).
final _numberedUnique = AppDatabase.numberedDocumentTables.values.toSet();

/// Highest change version accepted from the server (2200-01-01 in
/// milliseconds). Versions are millisecond clocks (≈ 1.8e12 today); a larger
/// one can only come from a broken or hand-made client and would overflow the
/// hybrid clock (`hlc + 1`), so it is rejected like any malformed change.
const maxSyncVersion = 7258118400000;

/// Unique columns that can collide between offline registers (spec §5).
/// `partial`: the index only covers non-deleted rows.

const _uniqueColumns = <String, ({String column, bool partial})>{
  'products': (column: 'barcode', partial: true),
  'customers': (column: 'card_number', partial: true),
  'gift_cards': (column: 'code', partial: false),
};

/// Kinds written to `sync_conflicts` by the engine.
abstract final class SyncConflictKind {
  static const uniqueBarcode = ConflictKinds.uniqueBarcode;
  static const uniqueCard = ConflictKinds.uniqueCard;
  static const uniqueGiftCode = ConflictKinds.uniqueGiftCode;
  static const negativeStock = ConflictKinds.negativeStock;
  static const negativeGiftBalance = ConflictKinds.negativeGiftBalance;
  static const negativeBonus = ConflictKinds.negativeBonus;

  /// Two documents with the same register code and number (a restored
  /// backup or a copied database): the newer one gets a suffixed code.
  static const uniqueNumber = ConflictKinds.uniqueNumber;

  /// A sale voided on one register and returned on another.
  static const voidReturn = ConflictKinds.voidReturn;

  /// More returned on several registers than was sold.
  static const overReturn = ConflictKinds.overReturn;

  /// This database turned out to be a copy (restored backup / cloned file)
  /// of a register already working in the store: it got a new device id
  /// and code.
  static const identity = ConflictKinds.identity;

  /// One gift card sale voided on two registers offline: both gave the
  /// money back, only one void is kept.
  static const doubleVoid = ConflictKinds.doubleVoid;

  /// One phone (IMEI) sold on two registers offline.
  static const imeiDoubleSale = ConflictKinds.serialDoubleSale;

  /// One phone (IMEI) received on two registers offline (stock 1 too high).
  static const imeiDoubleReceipt = ConflictKinds.serialDoubleReceipt;

  /// A change from the server that this database cannot store (a value of
  /// the wrong type, a missing required column, a broken constraint, an
  /// impossible version): skipped, so it never blocks the sync.
  static const rejected = ConflictKinds.rejected;

  /// A gift card spent on one register while its sale was voided (money
  /// refunded) on another.
  static const voidRedeem = ConflictKinds.voidRedeem;

  /// The users this database had before it joined a store were deactivated
  /// (their PINs could collide with the store's users).
  static const joinUsers = ConflictKinds.joinUsers;
}

enum SyncPhase {
  /// Sync is not configured on this device.
  off,
  idle,
  syncing,
  error,

  /// Last attempt failed with a network error.
  offline;

  String labelIn(AppLocalizations l) => switch (this) {
        off => l.syncPhaseOff,
        idle => l.syncPhaseIdle,
        syncing => l.syncPhaseSyncing,
        error => l.syncPhaseError,
        offline => l.syncPhaseOffline,
      };
}

/// Snapshot for the UI (`syncStatusProvider`).
class SyncStatus {
  const SyncStatus({
    this.phase = SyncPhase.off,
    this.pending = 0,
    this.lastSyncAt,
    this.lastError,
    this.storeId,
    this.storeName,
    this.environment,
    this.deviceCode,
    this.email,
    this.signedIn = false,
    this.nextRetryAt,
    this.clockSkew,
    this.subscription,
    this.timeMark,
    this.clockMark,
  });

  final SyncPhase phase;

  /// Entities waiting to be pushed (distinct rows in the unsynced outbox).
  final int pending;
  final DateTime? lastSyncAt;
  final SyncException? lastError;
  final String? storeId;
  final String? storeName;
  final StoreEnvironment? environment;

  /// This register's document code (`A`, `B`…); kept after disconnect.
  final String? deviceCode;

  /// Signed-in account (also known before a store is chosen).
  final String? email;
  final bool signedIn;

  /// When the scheduler retries after an error (backoff), if any.
  final DateTime? nextRetryAt;

  /// Last measured server − register clock difference (null: unknown).
  final Duration? clockSkew;

  /// R3: the cached subscription (null: never read = «Пилот»). It keeps
  /// applying after «Отключить» (disconnecting must not lift a limit); only
  /// joining ANOTHER store replaces it (`subscriptionProvider`).
  final CachedSubscription? subscription;

  /// R3: the latest time this database is known to have reached
  /// ([SyncKeys.timeMark], unsynced local changes, the subscription read):
  /// the subscription is never enforced at an earlier time.
  final DateTime? timeMark;

  /// The platform owner's control: the latest SERVER time this database is
  /// known to have reached (the stored mark — the corrected clock, advanced
  /// with the time elapsed while the app runs — and the subscription read),
  /// without the raw device times of unsynced changes in [timeMark]. A
  /// corrected clock far below it was set back (`LicenceIssue.clockBack`).
  final DateTime? clockMark;

  /// The register clock is off by more than [SyncService.clockSkewLimit].
  bool get clockSkewed => clockSkew != null && clockSkew!.abs() > SyncService.clockSkewLimit;

  /// The store was moved to the new DreamPOS (bridge 1.9): update the app.
  bool get migrated => lastError?.kind == SyncErrorKind.migrated;

  /// Connected to a store (sync runs).
  bool get configured => phase != SyncPhase.off;
  bool get isTestStore => environment == StoreEnvironment.test;

  SyncStatus copyWith({
    SyncPhase? phase,
    int? pending,
    DateTime? lastSyncAt,
    SyncException? lastError,
    bool clearError = false,
    String? storeId,
    String? storeName,
    StoreEnvironment? environment,
    String? deviceCode,
    String? email,
    bool? signedIn,
    DateTime? nextRetryAt,
    bool clearRetry = false,
  }) =>
      SyncStatus(
        phase: phase ?? this.phase,
        pending: pending ?? this.pending,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
        storeId: storeId ?? this.storeId,
        storeName: storeName ?? this.storeName,
        environment: environment ?? this.environment,
        deviceCode: deviceCode ?? this.deviceCode,
        email: email ?? this.email,
        signedIn: signedIn ?? this.signedIn,
        nextRetryAt: clearRetry ? null : (nextRetryAt ?? this.nextRetryAt),
        clockSkew: clockSkew,
        subscription: subscription,
        timeMark: timeMark,
        clockMark: clockMark,
      );

  @override
  String toString() => 'SyncStatus(${phase.name}, pending=$pending, store=$storeName, code=$deviceCode)';
}

/// What one [SyncService.syncNow] did.
class SyncReport {
  int pushed = 0;
  int pulled = 0;
  int applied = 0;
  int skipped = 0;
  int conflicts = 0;

  /// Remote changes waiting for their parent rows (see [SyncKeys.parked]).
  int parked = 0;

  /// Malformed remote changes skipped ([SyncConflictKind.rejected]).
  int rejected = 0;

  /// This database was found to be a copy of a working register and got a
  /// new device id/code during this sync.
  bool reidentified = false;

  @override
  String toString() => 'SyncReport(pushed=$pushed, pulled=$pulled, applied=$applied, skipped=$skipped, '
      'conflicts=$conflicts, parked=$parked)';
}

/// Timings of the scheduler (spec §9). Tests pass short ones.
class SyncSchedule {
  const SyncSchedule({
    this.period = const Duration(seconds: 30),
    this.debounce = const Duration(seconds: 3),
    this.backoffMin = const Duration(seconds: 30),
    this.backoffMax = const Duration(minutes: 5),
  });
  final Duration period;
  final Duration debounce;
  final Duration backoffMin;
  final Duration backoffMax;

  Duration backoff(int failures) {
    final ms = backoffMin.inMilliseconds * math.pow(2, math.max(0, failures - 1));
    return Duration(milliseconds: math.min(ms.toInt(), backoffMax.inMilliseconds));
  }
}

/// True inside `flutter test` (the scheduler is off there unless enabled).
bool get runningInFlutterTest {
  try {
    return Platform.environment.containsKey('FLUTTER_TEST');
  } catch (_) {
    return false;
  }
}

class _Conflict {
  _Conflict(this.kind, this.entity, this.entityId, this.payload);
  final String kind;
  final String entity;
  final String entityId;

  /// Stored language-neutral; rendered by [ConflictText] on display.
  final SyncConflictPayload payload;
}

class _Group {
  _Group(this.entity, this.entityId, this.last, this.at, {required this.user, required this.stat});
  final String entity;
  final String entityId;
  final int last;
  final int at;

  /// The outbox has person edits (`upsert`/`delete`) / bookkeeping (`stat`).
  final bool user;
  final bool stat;
  String get key => '$entity\u0000$entityId';
}

/// Which parts of a row a change carries / a local version covers.
enum _Part { user, stat }

/// `sync_row_versions.entity` of a part (the stat part has its own clock).
String _versionKey(String entity, _Part p) => p == _Part.user ? entity : '$entity#s';

/// Outbox ops of a part.
String _opsOf(_Part p) => p == _Part.user ? "('upsert', 'delete')" : "('stat')";

enum _Outcome { applied, skipped, deferred }

/// A remote change this database cannot store (see [SyncConflictKind.rejected]).
class _Rejected implements Exception {
  const _Rejected();
}

/// A local row whose unique value / document code was changed by the sync
/// (it lost a collision): the change is pushed like an edit, so every
/// register ends with the same values even when the registers judged the
/// collision differently (spec §5). [at] is just above the change that
/// made it lose, so a later real edit of the row still supersedes it.
class _Owed {
  _Owed(this.table, this.id, this.at);
  final String table;
  final String id;
  final int at;
}

/// SQL type affinity / nullability of a column (`PRAGMA table_info`).
class _Col {
  _Col(this.type, {required this.notNull, required this.hasDefault});
  final String type;
  final bool notNull;
  final bool hasDefault;
}

class _ApplyFlags {
  bool settingsChanged = false;

  /// A change of this device id was newer than the local row.
  bool ownNewer = false;
}

class _Fk {
  _Fk(this.column, this.table, this.to);
  final String column;
  final String table;
  final String to;
}

class _PreparedPush {
  _PreparedPush(this.changes, this.groups, {this.recorded = false});
  final List<SyncChange> changes;
  final List<_Group> groups;

  /// A conflict was recorded (a photo that cannot be sent).
  final bool recorded;
}

/// A pending photo of the outbox read (and re-encoded) BEFORE the push
/// transaction ([SyncService._encodePhotos]): encoding takes tens of
/// milliseconds per photo and must not hold the database (a sale waits for
/// it otherwise).
class _EncodedPhoto {
  _EncodedPhoto(this.last, {this.photo, this.unusable = false, this.failed = false});

  /// The outbox seq it was read for: a newer save meanwhile makes it stale.
  final int last;

  /// The photo to send; null = no photo (sent as a delete).
  final SyncPhoto? photo;

  /// Can never be sent ([SyncPhotoUnusable]): a conflict, marked done.
  final bool unusable;

  /// Could not be read now: stays pending for the next sync.
  final bool failed;
}

class SyncService {
  SyncService(
    this.db, {
    SyncTransportFactory? transportFactory,
    this.schedulerEnabled = false,
    this.schedule = const SyncSchedule(),
    this.pushBatchSize = 200,
    this.pullBatchSize = 500,
    this.pushBatchBytes = 1024 * 1024,
    this.pullPageBytes = 2 * 1024 * 1024,
    this.deviceName = 'DreamPOS',
    SecretStore secrets = const PlainSecretStore(),
    DateTime Function()? clock,
    SyncPhotoPort? photos,
  })  : _factory = transportFactory,
        _secrets = secrets,
        _clock = clock ?? DateTime.now,
        _photos = photos;

  final AppDatabase db;
  final SyncTransportFactory? _factory;

  /// Periodic / debounced sync. The app enables it; tests leave it off.
  final bool schedulerEnabled;
  final SyncSchedule schedule;
  final int pushBatchSize;
  final int pullBatchSize;

  /// A push batch ends once its payloads reach this many bytes (product
  /// photos are ≈ 110 KB each, so ≈ 9 photos): one request must go up
  /// within the request timeout (20 s) on a slow link, and 300 photos added
  /// at once go in many small batches. A batch whose push fails on the
  /// network halves the cap (down to [minPushBytes], [SyncKeys.pushBytes]);
  /// rows never share a batch with photos (sales are not held back by a
  /// slow photo upload). The transport also splits a commit by bytes
  /// (`FirebaseTransport.maxCommitBytes`).
  final int pushBatchBytes;

  /// A pull page whose payloads exceed this many bytes makes the next page
  /// smaller (down to [minPullPage]); small pages let it grow back to
  /// [pullBatchSize]. Rows are small; photos are not. A pull that fails on
  /// the network asks for a quarter of the page next time
  /// ([SyncKeys.pullPage]).
  final int pullPageBytes;

  /// Smallest pull page after big (photo) pages.
  static const minPullPage = 10;

  /// Smallest byte cap of a push batch after failed pushes (one photo).
  static const minPushBytes = 128 * 1024;

  /// Photo batches pushed in a row before a reduced cap doubles again.
  static const pushGrowAfter = 8;

  /// Page size of the photo catch-up query (≈ 1.1 MB of photos).
  static const photoCatchUpPage = 10;

  /// Photo changes per apply transaction of a pull page: each photo is a
  /// file write (fsync), and a sale waits for the database while the
  /// transaction runs.
  static const photosPerApply = 16;

  /// Syncs in a row a pending photo may fail to be read before it is given
  /// up as «not sent» (a conflict asks to choose the photo again).
  static const maxPhotoReadFailures = 5;

  /// Version of a photo queued by the catch-up or a new store (this
  /// register's own photo the store never had, see [_enqueuePhotos]): any
  /// photo set or removed by a person anywhere is newer and wins.
  static const photoSeedVersion = 1;

  /// Changes per page of the IMEI catch-up ([SyncKeys.imeiCatchUp]).
  static const imeiCatchUpPage = 50;

  /// Product photos (null: this engine does not sync photos; their changes
  /// are skipped like an unknown entity). The app passes M04's store.
  final SyncPhotoPort? _photos;

  /// Size of the next pull page ([pullPageBytes], [SyncKeys.pullPage]);
  /// null until read.
  int? _pullPage;

  /// Byte cap of the next push batch with photos ([SyncKeys.pushBytes]),
  /// and the photo batches pushed since it was reduced.
  int? _pushBytes;
  int _photoPushesOk = 0;

  /// Number of the current sync, and how many syncs in a row each pending
  /// photo could not be read ([maxPhotoReadFailures]).
  int _syncNo = 0;
  final _photoReadFailures = <String, ({int sync, int n})>{};

  /// Name sent with `register_device`.
  final String deviceName;

  /// Protects the stored refresh token (ПР‑124: DPAPI on Windows in the
  /// app, see `syncServiceProvider`; plain in tests).
  final SecretStore _secrets;

  /// Local clock (clock-skew telemetry; tests inject it).
  final DateTime Function() _clock;

  SyncTransport? _transport;
  final _statusCtl = StreamController<SyncStatus>.broadcast();
  SyncStatus _status = const SyncStatus();
  bool _initialized = false;
  bool _disposed = false;
  Future<void>? _initFuture;

  Future<void>? _lock;
  Future<SyncReport>? _running;
  bool _syncing = false;

  Timer? _periodic;
  Timer? _debounce;
  StreamSubscription<Set<TableUpdate>>? _updatesSub;
  bool _foreground = true;
  int _failures = 0;
  DateTime? _nextAttemptAt;

  /// Test hook: called before each remote change of a pull batch is applied
  /// (inside the batch transaction). Throwing simulates a crash mid-batch.
  @visibleForTesting
  Future<void> Function(int index, SyncChange change)? debugBeforeApply;

  /// Transport of the configured endpoint (null until signed in / configured).
  SyncTransport? get transport => _transport;

  SyncStatus get status => _status;

  /// [status] holds what this service read or did ([refreshStatus] or a
  /// sync ran); until then it is the empty start value (no store, no
  /// subscription), and the app shows the copy read at bootstrap instead
  /// (`bootSyncStatusProvider`).
  bool get statusLoaded => _statusLoaded;
  bool _statusLoaded = false;

  /// Status updates (also emitted for pending-count changes).
  Stream<SyncStatus> get statusStream => _statusCtl.stream;

  void _emit(SyncStatus s) {
    _status = s;
    _statusLoaded = true;
    if (!_disposed) _statusCtl.add(s);
  }

  /// Emits [change] of [status] (the phase, the error). Not while [status]
  /// is still the empty start value (no read of the state worked yet): that
  /// would show «no store, no subscription» — the till «not connected»,
  /// «Магазин телефонов» off — instead of the copy read at bootstrap.
  void _emitPhase(SyncStatus Function(SyncStatus) change) {
    if (_statusLoaded) _emit(change(_status));
  }

  // ------------------------------------------------------------- lifecycle

  /// Loads the stored state, creates the transport of a configured endpoint
  /// and starts the scheduler when connected. Safe to call repeatedly; never
  /// throws.
  Future<void> init() => _initFuture ??= _init();

  /// How long [init] waits before reading the stored state again after a
  /// failed read (one wait per retry; then it gives up as before).
  static const initRetries = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];

  Timer? _initRetryTimer;
  Completer<bool>? _initRetryWait;

  Future<void> _init() async {
    // A failed first read (the database busy at start) is tried again: it
    // left the status empty — no store, no subscription, «Магазин
    // телефонов» off — and the scheduler stopped until a manual sync.
    for (var attempt = 0;; attempt++) {
      try {
        await refreshStatus();
        break;
      } catch (e) {
        // DB closed (tests): stay off; syncNow reports it.
        if (_disposed || attempt >= initRetries.length) return;
        debugPrint('Sync state not read, retrying: $e');
        if (!await _waitInitRetry(initRetries[attempt])) return;
      }
    }
    try {
      _initialized = true;
      if (_status.configured) {
        _transport ??= await _makeTransport(silent: true);
        _startScheduler();
      }
    } catch (_) {
      // A broken endpoint: stay off; syncNow reports it.
    }
  }

  /// True after [d], false when the service was disposed meanwhile.
  Future<bool> _waitInitRetry(Duration d) {
    final wait = _initRetryWait = Completer<bool>();
    _initRetryTimer = Timer(d, () {
      if (!wait.isCompleted) wait.complete(!_disposed);
    });
    return wait.future;
  }

  void dispose() {
    _disposed = true;
    _initRetryTimer?.cancel();
    final wait = _initRetryWait;
    if (wait != null && !wait.isCompleted) wait.complete(false);
    _stopScheduler();
    _statusCtl.close();
  }

  /// Foreground/background (the periodic sync only runs in the foreground).
  void setForeground(bool value) {
    _foreground = value;
    if (value && _status.configured) unawaited(_tick());
  }

  /// Re-reads the persisted state into [status].
  Future<SyncStatus> refreshStatus() async {
    final st = await _allState();
    final skew = _skewOf(st);
    final sub = CachedSubscription.decode(st[SyncKeys.subscription]);
    final marks = await _timeMarks(st, skew, sub);
    final s = _statusOf(
      st,
      syncing: _syncing,
      pending: st[SyncKeys.connected] == '1' ? await pendingCount() : 0,
      deviceCode: await db.deviceCode(),
      nextRetryAt: _nextAttemptAt,
      clockSkew: skew,
      subscription: sub,
      timeMark: marks.floor,
      clockMark: marks.clock,
    );
    _emit(s);
    return s;
  }

  /// The status as [db] stored it, read without writing anything: the app
  /// reads it at bootstrap, before the first frame (`bootSyncStatusProvider`),
  /// so the store, its subscription and «Магазин телефонов» are there from
  /// the first frame instead of «off» until [init] read them. Like
  /// [refreshStatus] without the pending count (0) and with the time marks
  /// as stored (not raised).
  static Future<SyncStatus> storedStatus(AppDatabase db) async {
    final st = {for (final r in await db.select(db.syncState).get()) r.key: r.value};
    final sub = CachedSubscription.decode(st[SyncKeys.subscription]);
    final mark = int.tryParse(st[SyncKeys.timeMark] ?? '');
    final fetched = sub?.fetchedAt.millisecondsSinceEpoch;
    final clock = mark == null || (fetched != null && fetched > mark) ? fetched : mark;
    final at = clock == null ? null : DateTime.fromMillisecondsSinceEpoch(clock, isUtc: true);
    return _statusOf(
      st,
      syncing: false,
      pending: 0,
      deviceCode: await db.deviceCode(),
      clockSkew: _skewOf(st),
      subscription: sub,
      timeMark: at,
      clockMark: at,
    );
  }

  static Duration? _skewOf(Map<String, String> st) => switch (int.tryParse(st[SyncKeys.clockSkewMs] ?? '')) {
        final int ms => Duration(milliseconds: ms),
        null => null,
      };

  /// [SyncStatus] of the `sync_state` rows [st].
  static SyncStatus _statusOf(
    Map<String, String> st, {
    required bool syncing,
    required int pending,
    required String? deviceCode,
    DateTime? nextRetryAt,
    Duration? clockSkew,
    CachedSubscription? subscription,
    DateTime? timeMark,
    DateTime? clockMark,
  }) {
    final connected = st[SyncKeys.connected] == '1';
    final lastSync = int.tryParse(st[SyncKeys.lastSyncAt] ?? '');
    final lastError = SyncException.fromStored(st[SyncKeys.lastError]);
    final kind = lastError?.kind;
    return SyncStatus(
      phase: !connected
          ? SyncPhase.off
          : syncing
              ? SyncPhase.syncing
              : kind == null
                  ? SyncPhase.idle
                  : kind == SyncErrorKind.network
                      ? SyncPhase.offline
                      : SyncPhase.error,
      pending: pending,
      lastSyncAt: lastSync == null ? null : DateTime.fromMillisecondsSinceEpoch(lastSync),
      lastError: lastError,
      storeId: connected ? st[SyncKeys.storeId] : null,
      storeName: connected ? st[SyncKeys.storeName] : null,
      environment: connected && st[SyncKeys.storeEnv] != null ? StoreEnvironment.parse(st[SyncKeys.storeEnv]) : null,
      deviceCode: deviceCode,
      email: st[SyncKeys.email],
      signedIn: st[SyncKeys.refreshToken] != null,
      nextRetryAt: nextRetryAt,
      clockSkew: clockSkew,
      subscription: subscription,
      timeMark: timeMark,
      clockMark: clockMark,
    );
  }

  /// The stored mark as last written by this service, and the time elapsed
  /// since (monotonic: a wall clock set back does not stop it).
  int? _markWritten;
  final Stopwatch _markWatch = Stopwatch();

  /// [SyncStatus.timeMark] and [SyncStatus.clockMark]: raises the stored
  /// mark (at most once a minute) to the register's corrected clock or, when
  /// that is behind, to the last written mark plus the time elapsed since
  /// (so the mark keeps going while the app runs, whatever the wall clock
  /// does). The clock mark is the latest of the mark and the subscription
  /// read (server times only); the floor also takes the newest unsynced
  /// local change (raw device time).
  Future<({DateTime? floor, DateTime? clock})> _timeMarks(
      Map<String, String> st, Duration? skew, CachedSubscription? sub) async {
    try {
      final now = _clock().add(skew ?? Duration.zero).millisecondsSinceEpoch;
      var mark = int.tryParse(st[SyncKeys.timeMark] ?? '');
      final written = _markWritten;
      final elapsed = written != null && written == mark ? written + _markWatch.elapsedMilliseconds : null;
      final candidate = elapsed != null && elapsed > now ? elapsed : now;
      if (mark == null || candidate > mark + 60000) {
        await _set(SyncKeys.timeMark, '$candidate');
        mark = candidate;
        _markWritten = candidate;
        _markWatch
          ..reset()
          ..start();
      } else if (written != mark) {
        // A mark this service did not write (another start, a server
        // time): the elapsed time counts from now on.
        _markWritten = mark;
        _markWatch
          ..reset()
          ..start();
      }
      var clock = mark;
      final fetched = sub?.fetchedAt.millisecondsSinceEpoch;
      if (fetched != null && fetched > clock) clock = fetched;
      final row = await db.customSelect('SELECT MAX(at) AS m FROM sync_outbox WHERE synced_at IS NULL').getSingle();
      var floor = clock;
      final local = row.read<int?>('m');
      if (local != null && local > floor) floor = local;
      return (
        floor: DateTime.fromMillisecondsSinceEpoch(floor, isUtc: true),
        clock: DateTime.fromMillisecondsSinceEpoch(clock, isUtc: true),
      );
    } catch (e) {
      debugPrint('Time mark not read: $e');
      return (floor: null, clock: null);
    }
  }

  // ---------------------------------------------------------- sync_state io

  Future<Map<String, String>> _allState() async =>
      {for (final r in await db.select(db.syncState).get()) r.key: r.value};

  Future<String?> _get(String key) async =>
      (await (db.select(db.syncState)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _set(String key, String value) =>
      db.into(db.syncState).insertOnConflictUpdate(SyncStateCompanion.insert(key: key, value: value));

  Future<void> _del(String key) => (db.delete(db.syncState)..where((s) => s.key.equals(key))).go();

  /// This database's device id (uuid, generated once, kept forever).
  Future<String> deviceId() async {
    final v = await _get(SyncKeys.deviceId);
    if (v != null) return v;
    final id = _uuid.v4();
    await _set(SyncKeys.deviceId, id);
    return id;
  }

  /// Hybrid logical clock (highest version seen), never above
  /// [maxSyncVersion] (a clock poisoned before the bound existed).
  Future<int> _hlc() async => math.min(int.tryParse(await _get(SyncKeys.hlc) ?? '') ?? 0, maxSyncVersion);

  /// Last applied server seq.
  Future<int> pullCursor() async => int.tryParse(await _get(SyncKeys.pullCursor) ?? '') ?? 0;

  Future<bool> isConnected() async => await _get(SyncKeys.connected) == '1';

  /// Distinct entities waiting in the outbox.
  Future<int> pendingCount() async {
    final r = await db
        .customSelect("SELECT COUNT(DISTINCT entity || '/' || entity_id) AS n FROM sync_outbox WHERE synced_at IS NULL")
        .getSingle();
    return r.read<int>('n');
  }

  // ------------------------------------------------------------ transport

  Future<SyncTransport?> _makeTransport({bool silent = false}) async {
    final project = await _get(SyncKeys.projectId);
    final key = await _get(SyncKeys.apiKey);
    final f = _factory;
    if (project == null || key == null || f == null) {
      if (silent) return null;
      throw SyncException(SyncErrorKind.notConfigured);
    }
    return f(SyncEndpoint(projectId: project, apiKey: key));
  }

  /// Transport with a live session (restored from the stored refresh token).
  Future<SyncTransport> _ready() async {
    final t = _transport ??= await _makeTransport();
    if (t == null) throw SyncException(SyncErrorKind.notConfigured);
    if (t.session == null) {
      final token = await _refreshToken();
      if (token == null) throw SyncException(SyncErrorKind.notSignedIn);
      try {
        await t.restoreSession(token);
      } on SyncException catch (e) {
        if (e.kind == SyncErrorKind.auth) await _del(SyncKeys.refreshToken);
        rethrow;
      }
      await _persistSession();
    }
    return t;
  }

  /// Stores a rotated refresh token (never logged).
  Future<void> _persistSession() async {
    final s = _transport?.session;
    if (s == null) return;
    if (await _refreshToken() != s.refreshToken) await _setRefreshToken(s.refreshToken);
  }

  /// The stored refresh token (ПР‑124). A value this machine cannot
  /// unprotect (a database copied from another PC or Windows user, a
  /// damaged value) is deleted: the register is signed out of the cloud. A
  /// plain value written by an older version is re-written protected.
  Future<String?> _refreshToken() async {
    final raw = await _get(SyncKeys.refreshToken);
    if (raw == null) return null;
    final plain = _secrets.unprotect(raw);
    if (plain == null) {
      await _del(SyncKeys.refreshToken);
      return null;
    }
    if (_secrets.protects && !SecretStore.isProtected(raw)) await _setRefreshToken(plain);
    return plain;
  }

  /// Stores [token] protected; plain when the OS refuses (as before ПР‑124).
  Future<void> _setRefreshToken(String token) async {
    String value;
    try {
      value = _secrets.protect(token);
    } catch (_) {
      value = token;
    }
    await _set(SyncKeys.refreshToken, value);
  }

  Future<T> _exclusive<T>(Future<T> Function() body) async {
    while (_lock != null) {
      try {
        await _lock;
      } catch (_) {}
    }
    final c = Completer<void>();
    _lock = c.future;
    try {
      return await body();
    } finally {
      // Also after a failure: a refresh during the call rotated the refresh
      // token (the old one is revoked), see [_persistSessionQuietly].
      await _persistSessionQuietly();
      _lock = null;
      c.complete();
    }
  }

  /// [_persistSession] that never throws. The transport refreshes an expired
  /// access token by itself and the cloud may rotate the refresh token: the new one
  /// must be stored whatever happens next (a push failing after a successful
  /// refresh), or the next app start restores a revoked token and the
  /// register has to sign in to the cloud again.
  Future<void> _persistSessionQuietly() async {
    try {
      await _persistSession();
    } catch (_) {
      // database closed (tests / shutdown): nothing to keep
    }
  }

  // ------------------------------------------------------------- connect

  /// Signs in to [endpoint] (spec §10 step 1). Stores the endpoint, e-mail and
  /// refresh token — never the password. On a connected database only the
  /// same endpoint is accepted (re-sign-in after «session expired»).
  Future<SyncSession> signIn({required SyncEndpoint endpoint, required String email, required String password}) =>
      _authenticate(endpoint, (t) => t.signIn(email: email.trim(), password: password));

  /// «Создать аккаунт владельца»: registers a new account in [endpoint]'s
  /// cloud project and signs it in. Stored exactly like [signIn] (endpoint,
  /// e-mail, refresh token — never the password). Only on a database that is
  /// not connected: a new account is not a member of the connected store.
  Future<SyncSession> signUp({required SyncEndpoint endpoint, required String email, required String password}) =>
      _authenticate(endpoint, (t) => t.signUp(email: email.trim(), password: password), signUp: true);

  Future<SyncSession> _authenticate(SyncEndpoint endpoint, Future<SyncSession> Function(SyncTransport t) auth,
          {bool signUp = false}) =>
      _exclusive(() async {
        final f = _factory;
        if (f == null) throw SyncException(SyncErrorKind.notConfigured);
        if (await isConnected()) {
          if (signUp) throw SyncException(SyncErrorKind.alreadyConnected);
          final project = await _get(SyncKeys.projectId);
          final key = await _get(SyncKeys.apiKey);
          if (project != endpoint.projectId || key != endpoint.apiKey) {
            throw SyncException(SyncErrorKind.alreadyConnected);
          }
        }
        final t = f(endpoint);
        final session = await auth(t);
        _transport = t;
        // profiles/{uid} (D-027): platform admins find the account by
        // e-mail. Best effort: an old rules version or no connection must
        // not fail the sign-in.
        try {
          await t.touchProfile();
        } catch (_) {}
        await db.transaction(() async {
          await _set(SyncKeys.projectId, endpoint.projectId);
          await _set(SyncKeys.apiKey, endpoint.apiKey);
          await _set(SyncKeys.email, session.email);
          await _setRefreshToken(session.refreshToken);
        });
        await refreshStatus();
        return session;
      });

  /// Stores the signed-in account can join.
  Future<List<StoreInfo>> listStores() async {
    try {
      final t = await _ready();
      return await t.listStores();
    } finally {
      await _persistSessionQuietly();
    }
  }

  /// True when the database has rows in any [businessDataTables] table.
  Future<bool> hasBusinessData() async {
    final sql = businessDataTables.map((t) => 'SELECT 1 FROM $t').join(' UNION ALL ');
    return (await db.customSelect('SELECT EXISTS ($sql) AS e').getSingle()).read<int>('e') == 1;
  }

  Future<bool> _isDemo() async => await db.getSetting('demo_mode') == '1';

  /// Why this database cannot join an existing store (localized), or null.
  /// With [storeId]: reconnecting to the store this database was
  /// disconnected from is allowed even with business data (its own data is
  /// already there; changes made meanwhile are pushed).
  Future<String?> joinBlockReason({String? storeId}) async {
    if (await isConnected()) return SyncException(SyncErrorKind.alreadyConnected).message;
    if (storeId != null && storeId == await _get(SyncKeys.storeId)) return null;
    if (await hasBusinessData()) return SyncException(SyncErrorKind.notEmpty).message;
    return null;
  }

  /// The store this (now disconnected) database was connected to, which it
  /// may rejoin despite having data; null when connected or never connected.
  Future<({String id, String? name})?> previousStore() async {
    if (await isConnected()) return null;
    final id = await _get(SyncKeys.storeId);
    return id == null ? null : (id: id, name: await _get(SyncKeys.storeName));
  }

  /// This database was connected to a `test` store (it may hold test data
  /// pulled from other registers), so it must not seed a production store.
  Future<bool> wasOnTestStore() async => await _get(SyncKeys.storeEnv) == StoreEnvironment.test.wire;

  /// «Создать магазин в облаке»: creates the store (this database becomes its
  /// first register), registers the device (code `A`), enqueues EVERY row of
  /// every synced table and every synced setting, then pushes. A demo
  /// database, or one that was on a test store (test data of other
  /// registers), may only create a `test` store. A store created by an
  /// earlier attempt whose device registration failed is reused.
  Future<StoreInfo> createStoreAndUpload({required String name, required StoreEnvironment environment}) =>
      _exclusive(() async {
        if (await isConnected()) throw SyncException(SyncErrorKind.alreadyConnected);
        if (environment == StoreEnvironment.production) {
          if (await _isDemo()) throw SyncException(SyncErrorKind.environmentMismatch);
          if (await wasOnTestStore()) throw SyncException(SyncErrorKind.testData);
        }
        final t = await _ready();
        final trimmed = name.trim();
        final pending = await _reusablePendingStore(t, trimmed, environment);
        final info = pending.info ?? await _createPendingStore(t, trimmed, environment, pending.id ?? _uuid.v4());
        final devId = await deviceId();
        final reg = await t.registerDevice(storeId: info.id, deviceId: devId, name: deviceName);
        await _persistSession();
        final oldCode = await db.deviceCode();
        final own = AppDatabase.parseOwnShifts(await db.getSetting(AppDatabase.ownShiftsSettingKey));
        await db.transaction(() async {
          await _connect(info, reg.code);
          await _del(SyncKeys.pendingStore);
          await _recodeOwnShifts(oldCode, reg.code, own);
          // A new store has no photos of its own: ours are queued with the
          // rows, nothing to catch up. Same for IMEI rows.
          if (await enqueueEverything()) await _set(SyncKeys.photoCatchUp, '1');
          await _set(SyncKeys.imeiCatchUp, '1');
        });
        db.notifyUpdates({const TableUpdate('shifts'), const TableUpdate(settingsTable)});
        await refreshStatus();
        _startScheduler();
        try {
          await _runSync();
        } on SyncException {
          // Connected; the upload continues on the next sync (status shows it).
        }
        return info;
      });

  /// A new store gave this database the code [newCode] (D-025): its own
  /// open shift (opened before sync, or under its code in a store it was
  /// disconnected from, or kept after a restore) gets the new code, so it
  /// stays the current shift. Open shifts of OTHER registers of the old
  /// store that happen to carry [newCode] are renamed `<code>~XXXX` (like
  /// duplicate document numbers), so they never become this register's
  /// current shift. Nothing of the old store sees this: the new store
  /// starts from this upload.
  Future<void> _recodeOwnShifts(String? oldCode, String newCode, Set<String> own) async {
    final ownIn = own.isEmpty ? "('')" : '(${List.filled(own.length, '?').join(', ')})';
    if (oldCode != null && oldCode != newCode) {
      await db.customStatement(
          "UPDATE shifts SET device_code = device_code || '~' || upper(substr(id, 1, 4)) "
          "WHERE status = 'open' AND device_code = ? AND id NOT IN $ownIn",
          [newCode, ...own]);
    }
    await db.customStatement(
        "UPDATE shifts SET device_code = ? WHERE status = 'open' "
        'AND (device_code IS NULL OR device_code = ? OR id IN $ownIn)',
        [newCode, oldCode ?? newCode, ...own]);
    await db.customStatement('DELETE FROM settings WHERE key = ?', [AppDatabase.ownShiftsSettingKey]);
  }

  /// Creates the store under [id], which is saved BEFORE the request: when
  /// the create reaches the cloud but its answer is lost, the retry sends the
  /// same id and gets that store back instead of making a second one.
  Future<StoreInfo> _createPendingStore(SyncTransport t, String name, StoreEnvironment env, String id) async {
    await _set(SyncKeys.pendingStore, jsonEncode({'id': id, 'name': name, 'env': env.wire, 'uid': t.session?.userId}));
    try {
      return await t.createStore(name: name, environment: env, storeId: id);
    } on SyncException catch (e) {
      // The id belongs to someone else: the next attempt takes a new one.
      if (e.kind == SyncErrorKind.forbidden) await _del(SyncKeys.pendingStore);
      rethrow;
    }
  }

  /// An interrupted [createStoreAndUpload] (same name, environment and
  /// account): `info` = its store when it exists and is still empty; `id` =
  /// the id to create the store with when the earlier request never created
  /// it (or its answer was lost). Both null: start afresh.
  Future<({StoreInfo? info, String? id})> _reusablePendingStore(
      SyncTransport t, String name, StoreEnvironment env) async {
    const none = (info: null, id: null);
    final raw = await _get(SyncKeys.pendingStore);
    if (raw == null) return none;
    try {
      final m = jsonDecode(raw) as Map<String, Object?>;
      if (m['name'] != name || m['env'] != env.wire) return none;
      final uid = m['uid'];
      if (uid != null && uid != t.session?.userId) return none;
      final id = m['id']! as String;
      try {
        final info = await t.storeInfo(id);
        return info.hasData || info.environment != env ? none : (info: info, id: id);
      } on SyncException catch (e) {
        if (e.kind == SyncErrorKind.storeNotFound) return (info: null, id: id);
        if (e.kind == SyncErrorKind.forbidden) {
          await _del(SyncKeys.pendingStore);
          return none;
        }
        rethrow;
      }
    } on FormatException {
      return none;
    } on TypeError {
      return none;
    }
  }

  /// «Подключить к существующему»: only a database without business data (or
  /// one reconnecting to the store it was disconnected from). Registers the
  /// device (next letter code), pulls everything and marks setup done
  /// (`setup_done = 1` after the first complete sync; if that sync fails the
  /// database stays connected and a later [syncNow] finishes the join).
  Future<StoreInfo> joinStore(String storeId) => _exclusive(() async {
        if (await isConnected()) throw SyncException(SyncErrorKind.alreadyConnected);
        final t = await _ready();
        final info = await t.storeInfo(storeId);
        if (info.environment == StoreEnvironment.production && await _isDemo()) {
          throw SyncException(SyncErrorKind.environmentMismatch);
        }
        final reconnect = await _get(SyncKeys.storeId) == storeId;
        final aborted = await _get(SyncKeys.joinAborted) == '1';
        // After an aborted join only that store: its pulled rows (users
        // too, which are not «business data») must not reach another one.
        if (aborted && !reconnect) throw SyncException(SyncErrorKind.notEmpty);
        if (!reconnect && await hasBusinessData()) throw SyncException(SyncErrorKind.notEmpty);
        if (!reconnect) await _checkRegisterLimit(t, storeId);
        final reg = await t.registerDevice(storeId: storeId, deviceId: await deviceId(), name: deviceName);
        await _persistSession();
        await db.transaction(() async {
          await _connect(info, reg.code);
          // The aborted join is finished like a first join (setup_done
          // after the first complete sync); its outbox and local-user list
          // were kept by the disconnect.
          if (aborted) await _set(SyncKeys.joinPending, '1');
          if (!reconnect) {
            // The outbox of a never-connected database is pruned on open
            // (AppDatabase.pruneUnconnectedOutbox): upload its users,
            // registers and work sessions from the rows themselves. The
            // first (full) pull brings every photo of the store: nothing to
            // catch up. A reconnect keeps the key as it was (a database
            // connected by a version without photo sync catches up).
            if (await enqueueEverything()) await _set(SyncKeys.photoCatchUp, '1');
            await _set(SyncKeys.imeiCatchUp, '1');
            // Fresh install: the store's settings win over local defaults.
            await db.customStatement("DELETE FROM sync_outbox WHERE entity = 'settings' AND synced_at IS NULL");
            await _set(SyncKeys.joinPending, '1');
            // Users made here before joining (the local setup wizard's
            // owner…) can share a PIN with a store user: salted hashes
            // cannot be compared, and one PIN would log in different people
            // on different registers. They are deactivated after the pull.
            final local = await db
                .customSelect('SELECT id FROM users WHERE is_active = 1 AND deleted_at IS NULL ORDER BY rowid')
                .get();
            if (local.isNotEmpty) {
              await _set(SyncKeys.joinLocalUsers, jsonEncode([for (final r in local) r.read<String>('id')]));
            }
          }
        });
        await refreshStatus();
        _startScheduler();
        await _runSync(); // sets setup_done once everything is pulled
        return info;
      });

  /// R3: how often the store's state (subscription document and block) is
  /// read, before a sync, while the store is confirmed and not blocked.
  /// Prod builds stop selling three days after the last successful read
  /// (`SubscriptionState.offlineLimit`), so it is read every hour.
  static const subscriptionEvery = Duration(hours: 1);

  /// R3: the same while the platform owner has not confirmed the store yet,
  /// or blocked it: a confirmation or an unblock reaches the till within
  /// minutes.
  static const subscriptionEveryWaiting = Duration(minutes: 2);

  /// R3: how long a failed read waits before it is tried again.
  static const subscriptionRetry = Duration(minutes: 5);

  /// R3: reads the store's subscription and its block, before the pull (a
  /// blocked store's pull is refused, and it must still learn about the
  /// block and its end), at most every [subscriptionEvery] /
  /// [subscriptionEveryWaiting] (or at once after [syncNow] with
  /// `checkSubscription`), and caches them in `sync_state` with the server
  /// time of the read. A failure is never a sync error: the cache stays
  /// (rules older than R3 refuse the read; a store never read counts as
  /// «Пилот», in a prod build as not checked). A store switch the cache of
  /// the same store had on stays on while the document has no key for it
  /// ([keepStoreSwitches]).
  Future<void> _refreshSubscription(SyncTransport t, String storeId, {bool force = false}) async {
    if (t is! SubscriptionReader) return;
    final forced = force || _subscriptionForced;
    _subscriptionForced = false;
    final now = DateTime.now();
    final skewMs = int.tryParse(await _get(SyncKeys.clockSkewMs) ?? '') ?? 0;
    final serverNow = now.toUtc().add(Duration(milliseconds: skewMs));
    if (!forced) {
      final cache = CachedSubscription.decode(await _get(SyncKeys.subscription));
      if (cache != null && cache.storeId == storeId) {
        final every = cache.subscription == null || cache.blocked ? subscriptionEveryWaiting : subscriptionEvery;
        final age = serverNow.difference(cache.fetchedAt);
        if (!age.isNegative && age < every) return;
      }
      final failed = int.tryParse(await _get(SyncKeys.subscriptionFailedAt) ?? '');
      if (failed != null) {
        // A clock moved back since the failure must not stretch the wait.
        final since = now.difference(DateTime.fromMillisecondsSinceEpoch(failed));
        if (!since.isNegative && since < subscriptionRetry) return;
      }
    }
    try {
      final info = await t.storeInfo(storeId);
      final f = await (t as SubscriptionReader).readSubscription(storeId);
      // «Магазин телефонов» seen on for this store stays on until the
      // document says false (an older console drops the key it does not
      // know; keepStoreSwitches).
      final sub = keepStoreSwitches(f == null ? null : StoreSubscription.fromFields(f),
          CachedSubscription.decode(await _get(SyncKeys.subscription)), storeId);
      // The server's time of this read (the offline limit counts from it).
      final k = t is ClockSkewSource ? (t as ClockSkewSource).clockSkew : null;
      final at = k == null ? serverNow : DateTime.now().toUtc().add(k.skew);
      await _set(
          SyncKeys.subscription,
          CachedSubscription(
            storeId: storeId,
            subscription: sub,
            fetchedAt: at,
            blocked: info.blocked,
            blockedReason: info.blockedReason,
          ).encode());
      await _del(SyncKeys.subscriptionFailedAt);
    } catch (e) {
      debugPrint('Subscription not read: $e');
      await _set(SyncKeys.subscriptionFailedAt, '${now.millisecondsSinceEpoch}');
    }
  }

  /// R3 register limit at join: when the store's subscription limits its
  /// registers and that many other registers were active recently, joining
  /// is refused ([SyncErrorKind.tariffLimit]). Anything unreadable lets the
  /// join go on (the limit is not enforced by the cloud either).
  Future<void> _checkRegisterLimit(SyncTransport t, String storeId) async {
    if (t is! SubscriptionReader) return;
    final r = t as SubscriptionReader;
    StoreSubscription? sub;
    try {
      final f = await r.readSubscription(storeId);
      if (f == null) return;
      sub = StoreSubscription.fromFields(f);
    } catch (_) {
      return;
    }
    if (sub == null) return;
    final limit = sub.limit(SubLimit.registers);
    if (limit == null) return;
    int active;
    try {
      active = await r.activeDeviceCount(storeId, exceptDeviceId: await deviceId(), within: const Duration(days: 30));
    } catch (_) {
      return;
    }
    if (active >= limit) throw SyncException(SyncErrorKind.tariffLimit, detail: 'registers');
  }

  /// How long a refused cloud rename waits before it is tried again (rules
  /// older than R5a refuse it; nothing else depends on it).
  static const storeRenameRetry = Duration(hours: 6);

  /// R5a: the store's name is the synced setting `store_name`, so a rename
  /// on one register reaches every register through the change log. Here
  /// the cloud follows (store document: platform console, «Подключиться»
  /// lists; this account's index entry) and so does this register's
  /// `sync_state.store_name` (Settings → Синхронизация «Магазин»). Runs
  /// after every successful sync but writes only while the names differ.
  /// A failure is never a sync error: the local name is updated anyway only
  /// after the cloud accepted it, and the next try waits [storeRenameRetry].
  Future<void> _propagateStoreName(SyncTransport t, String storeId) async {
    final name = (await db.getSetting('store_name'))?.trim() ?? '';
    final base = await _get(SyncKeys.storeNameBase);
    // A join's first download brings the store's own setting: the baseline,
    // not a rename. Same for a register connected before R5a.
    if (base == null || await _get(SyncKeys.joinPending) == '1') {
      await _set(SyncKeys.storeNameBase, name);
      return;
    }
    if (name.isEmpty || name.length > 200 || name == base) return;
    if (t is! StoreRenamer) return;
    final failed = await _get(SyncKeys.storeRenameFailed);
    if (failed != null) {
      final bar = failed.indexOf('|');
      final at = int.tryParse(bar < 0 ? failed : failed.substring(0, bar));
      final forName = bar < 0 ? null : failed.substring(bar + 1);
      if (at != null &&
          forName == name &&
          DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) < storeRenameRetry) {
        return;
      }
    }
    try {
      await (t as StoreRenamer).renameStore(storeId, name);
    } catch (e) {
      debugPrint('Store rename not sent to the cloud: $e');
      await _set(SyncKeys.storeRenameFailed, '${DateTime.now().millisecondsSinceEpoch}|$name');
      return;
    }
    await _set(SyncKeys.storeName, name);
    await _set(SyncKeys.storeNameBase, name);
    await _del(SyncKeys.storeRenameFailed);
  }

  /// A join whose first download has not finished yet (the app was closed
  /// or the network failed): the setup wizard resumes it instead of creating
  /// a local store on a connected database.
  Future<bool> joinPending() async => await isConnected() && await _get(SyncKeys.joinPending) == '1';

  /// True after [abortJoin] until a join completes: the setup wizard then
  /// offers only joining that store again.
  Future<bool> joinAborted() async => !await isConnected() && await _get(SyncKeys.joinAborted) == '1';

  /// «Отключиться от магазина» while the first download of a join keeps
  /// failing (R4 exit path): [disconnect] (nothing is deleted) and, when
  /// the join had not finished, mark it aborted (see [SyncKeys.joinAborted]).
  Future<void> abortJoin() async {
    final pending = await joinPending();
    await disconnect();
    if (pending) await _set(SyncKeys.joinAborted, '1');
  }

  Future<void> _connect(StoreInfo info, String code) async {
    await db.setSetting(deviceCodeSettingKey, code);
    await _set(SyncKeys.storeId, info.id);
    await _set(SyncKeys.storeName, info.name);
    await _set(SyncKeys.storeNameBase, (await db.getSetting('store_name'))?.trim() ?? '');
    await _set(SyncKeys.storeEnv, info.environment.wire);
    await _set(SyncKeys.pullCursor, '0');
    await _set(SyncKeys.pullCursorSeen, '0');
    await _set(SyncKeys.connected, '1');
    await _del(SyncKeys.pushInflight);
    await _del(SyncKeys.lastError);
    await _del(SyncKeys.parked);
  }

  /// Replaces the unsynced outbox with one entry per row of every synced
  /// table (parents first), per synced setting and per product photo (of a
  /// product that is not deleted). Returns true when the photos were
  /// queued; false without a photo store or when they could not be listed
  /// (then the photo catch-up of a later sync does it, see
  /// [SyncKeys.photoCatchUp]).
  @visibleForTesting
  Future<bool> enqueueEverything() async {
    final photoIds = await _photoIds();
    await db.transaction(() async {
      await db.customStatement('DELETE FROM sync_outbox WHERE synced_at IS NULL');
      for (final t in syncedTables) {
        await db.customStatement('INSERT INTO sync_outbox (entity, entity_id, op, at) '
            "SELECT '$t', id, 'upsert', $sqlNowMs FROM $t ORDER BY created_at, rowid");
      }
      final keys = await db.customSelect('SELECT key FROM settings ORDER BY key').get();
      for (final r in keys) {
        final key = r.read<String>('key');
        if (isLocalSettingKey(key)) continue;
        await db.customStatement(
            "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('settings', ?, 'upsert', $sqlNowMs)",
            [key]);
      }
      await _enqueuePhotos(photoIds ?? const {}, seed: true);
    });
    return photoIds != null;
  }

  /// Product ids with a photo here; null without a photo store or when the
  /// photos cannot be listed now.
  Future<Set<String>?> _photoIds() async {
    final port = _photos;
    if (port == null) return null;
    try {
      return await port.ids();
    } catch (e) {
      debugPrint('Product photos not listed: $e');
      return null;
    }
  }

  /// Queues an upload of the photos [ids] (products of the synced table
  /// that are not deleted). With [unknownOnly], only photos the store does
  /// not know: no version (never sent or received) and nothing pending.
  ///
  /// [seed]: photos this register had before it synced photos (a new store,
  /// the catch-up), not a person's edit now: queued with `at = 0`, sent
  /// with [photoSeedVersion], so a photo someone set elsewhere and has not
  /// sent yet still wins over it («если у товара фото уже есть в облаке,
  /// остаётся облачное»).
  Future<void> _enqueuePhotos(Set<String> ids, {bool unknownOnly = false, bool seed = false}) async {
    for (final id in ids) {
      if (!SyncPhoto.safeId.hasMatch(id)) continue;
      await db.customStatement(
          "INSERT INTO sync_outbox (entity, entity_id, op, at) SELECT ?, ?, 'upsert', ${seed ? '0' : sqlNowMs} "
          'WHERE EXISTS (SELECT 1 FROM products WHERE id = ? AND deleted_at IS NULL)'
          '${unknownOnly ? ' AND NOT EXISTS (SELECT 1 FROM sync_row_versions WHERE entity = ? AND entity_id = ?) '
              'AND NOT EXISTS (SELECT 1 FROM sync_outbox WHERE entity = ? AND entity_id = ? AND synced_at IS NULL)' : ''}',
          [
            productPhotoEntity,
            id,
            id,
            if (unknownOnly) ...[productPhotoEntity, id, productPhotoEntity, id],
          ]);
    }
  }

  /// Stops sync, signs out and clears the tokens and the cursor. Keeps all
  /// data, the device id/code (numbers stay unique), the HLC and row
  /// versions, the outbox (changes made while disconnected are pushed after
  /// reconnecting to the same store) and the endpoint/e-mail for convenience.
  Future<void> disconnect() => _exclusive(() async {
        _stopScheduler();
        try {
          await _transport?.signOut();
        } catch (_) {}
        _transport = null;
        await db.transaction(() async {
          for (final k in [
            SyncKeys.connected,
            SyncKeys.refreshToken,
            SyncKeys.pullCursor,
            SyncKeys.pullCursorSeen,
            SyncKeys.pushInflight,
            SyncKeys.lastError,
            SyncKeys.joinPending,
            SyncKeys.parked,
          ]) {
            await _del(k);
          }
        });
        _failures = 0;
        _nextAttemptAt = null;
        await refreshStatus();
      });

  // ---------------------------------------------------------------- sync

  /// Push, then pull (spec §9). One sync at a time: a call while another runs
  /// returns that run. Throws [SyncException]; the status shows the outcome.
  ///
  /// [checkSubscription] (the manual «Синхронизировать»): the store's
  /// subscription is read again even when the last read is recent.
  Future<SyncReport> syncNow({bool checkSubscription = false}) {
    if (checkSubscription) _subscriptionForced = true;
    final r = _running;
    if (r != null) return r;
    return _exclusive(_runSync);
  }

  /// The next sync reads the subscription regardless of [subscriptionEvery].
  bool _subscriptionForced = false;

  Future<SyncReport> _runSync() {
    final f = _running = _doSync();
    return f.whenComplete(() {
      if (identical(_running, f)) _running = null;
    });
  }

  Future<SyncReport> _doSync() async {
    if (!await isConnected()) throw SyncException(SyncErrorKind.notConfigured);
    _syncing = true;
    _syncNo++;
    // The first read of the state failed and init waits to try again: read
    // it now, so «syncing» keeps the store and its subscription.
    if (!_statusLoaded) {
      try {
        await refreshStatus();
      } catch (_) {}
    }
    _emitPhase((s) => s.copyWith(phase: SyncPhase.syncing));
    final report = SyncReport();
    try {
      final t = await _ready();
      final storeId = (await _get(SyncKeys.storeId))!;
      // R3: the store's state first, so a blocked store (whose pull and
      // registration the rules refuse) still learns about its block and its
      // end (only reads, which a blocked store's members may do).
      await _refreshSubscription(t, storeId);
      // Pull first (see the file header), then push under the — possibly
      // new — device id. A reidentification owed by an earlier failed sync
      // is done before anything else.
      await _reidentifyIfPending(t, storeId, report);
      await _catchUpAgainAfterOlderBuild();
      // A pull from seq 0 brings every photo change: no catch-up query.
      final fullPull = await pullCursor() == 0;
      await _pull(t, storeId, await deviceId(), report);
      await _retireJoinLocalUsers(report);
      await _reidentifyIfPending(t, storeId, report);
      report.pushed = await _push(t, storeId, await deviceId());
      await _propagateStoreName(t, storeId);
      await _persistSession();
      await _noteClockSkew();
      // After the push: a slow or failing catch-up page never holds back
      // this register's sales (it continues where it stopped on the next
      // sync). What the catch-up owes back (LWW) goes out at once.
      if (await _imeiCatchUp(t, storeId, await deviceId(), report, fullPull: fullPull)) {
        report.pushed += await _push(t, storeId, await deviceId());
      }
      if (await _photoCatchUp(t, storeId, await deviceId(), report, fullPull: fullPull)) {
        report.pushed += await _push(t, storeId, await deviceId());
      }
      await cleanupOutbox();
      await _set(SyncKeys.lastSyncAt, '${DateTime.now().millisecondsSinceEpoch}');
      await _del(SyncKeys.lastError);
      // R1: a restored file has synced (and been re-identified if needed):
      // store barcodes may be generated again.
      await db.customStatement('DELETE FROM settings WHERE key = ?', [AppDatabase.restoredUnsyncedSettingKey]);
      if (await _get(SyncKeys.joinPending) == '1') {
        await db.setSetting('setup_done', '1');
        await _del(SyncKeys.joinPending);
        await _del(SyncKeys.joinAborted);
      }
      _failures = 0;
      _nextAttemptAt = null;
      _syncing = false;
      await refreshStatus();
      return report;
    } catch (e, st) {
      _syncing = false;
      final ex = e is SyncException ? e : SyncException(SyncErrorKind.protocol, detail: e.runtimeType.toString(), cause: e);
      _failures++;
      // A moved store (bridge 1.9) is not retried automatically.
      _nextAttemptAt = ex.kind == SyncErrorKind.migrated ? null : DateTime.now().add(schedule.backoff(_failures));
      // A refused sync may mean a block made since the last read: the next
      // sync (within the backoff, minutes) reads the store's state again,
      // so the till stops selling within minutes of the block.
      if (ex.kind == SyncErrorKind.blocked || ex.kind == SyncErrorKind.forbidden) _subscriptionForced = true;
      try {
        await _noteClockSkew();
      } catch (_) {}
      try {
        await _set(SyncKeys.lastError, ex.stored);
        await refreshStatus();
      } catch (_) {}
      _emitPhase((s) => s.copyWith(
          phase: ex.isTransient ? SyncPhase.offline : SyncPhase.error, lastError: ex, nextRetryAt: _nextAttemptAt));
      if (e is SyncException) rethrow;
      Error.throwWithStackTrace(ex, st);
    }
  }

  /// After the first complete pull of a join: the users this database had
  /// before joining ([SyncKeys.joinLocalUsers]) are deactivated (and their
  /// open work sessions ended) before they are pushed, so no register ever
  /// sees them active. Their PINs could match a store user's PIN; the
  /// store's users are the ones to log in with (an owner may activate one
  /// again with a new PIN, which checks uniqueness). Only when the store
  /// has an active owner / admin of its own: a join never locks everybody
  /// out. Surfaced as a [SyncConflictKind.joinUsers] conflict.
  Future<void> _retireJoinLocalUsers(SyncReport report) async {
    final raw = await _get(SyncKeys.joinLocalUsers);
    if (raw == null) return;
    var ids = const <String>[];
    try {
      ids = [for (final e in jsonDecode(raw) as List) e as String];
    } on Object {
      // unreadable: nothing to do
    }
    final retired = await db.transaction(() async {
      await _del(SyncKeys.joinLocalUsers);
      if (ids.isEmpty) return false;
      final marks = List.filled(ids.length, '?').join(', ');
      final storeAdmin = await db.customSelect(
          'SELECT 1 FROM users WHERE is_active = 1 AND deleted_at IS NULL '
          "AND role IN ('owner', 'admin') AND id NOT IN ($marks) LIMIT 1",
          variables: [for (final id in ids) Variable.withString(id)]).get();
      if (storeAdmin.isEmpty) return false;
      final local = await (db.select(db.users)
            ..where((u) => u.id.isIn(ids) & u.isActive.equals(true) & u.deletedAt.isNull())
            ..orderBy([(u) => OrderingTerm.asc(u.name)]))
          .get();
      if (local.isEmpty) return false;
      final now = DateTime.now();
      final localIds = [for (final u in local) u.id];
      await (db.update(db.users)..where((u) => u.id.isIn(localIds)))
          .write(UsersCompanion(isActive: const Value(false), updatedAt: Value(now)));
      await (db.update(db.workSessions)
            ..where((w) => w.userId.isIn(localIds) & w.endedAt.isNull() & w.deletedAt.isNull()))
          .write(WorkSessionsCompanion(endedAt: Value(now), updatedAt: Value(now)));
      for (final u in local) {
        await db.audit(AuditCodes.userDeactivate, entity: 'user', entityId: u.id, details: SyncConflictKind.joinUsers);
      }
      await _record(_Conflict(SyncConflictKind.joinUsers, 'users', local.first.id,
          SyncConflictPayload.joinUsers(names: [for (final u in local) u.name])));
      return true;
    });
    if (!retired) return;
    report.conflicts++;
    db.notifyUpdates({
      const TableUpdate('users'),
      const TableUpdate('work_sessions'),
      const TableUpdate('notifications'),
      const TableUpdate('sync_conflicts'),
    });
  }

  /// Deletes outbox rows synced more than [age] ago (local bookkeeping only).
  Future<int> cleanupOutbox({Duration age = const Duration(days: 7)}) => (db.delete(db.syncOutbox)
        ..where((o) => o.syncedAt.isNotNull() & o.syncedAt.isSmallerThanValue(DateTime.now().subtract(age))))
      .go();

  // ---------------------------------------------------------------- push

  Future<int> _push(SyncTransport t, String storeId, String devId) async {
    var total = 0;
    while (true) {
      final cap = await _pushBytesNow();
      final photos = await _encodePhotos(cap);
      final batch = await _preparePush(devId, photos, cap);
      if (batch == null) break;
      if (batch.recorded) {
        db.notifyUpdates({const TableUpdate('notifications'), const TableUpdate('sync_conflicts')});
      }
      // Only entries that wait (a photo that cannot be read right now): the
      // next sync tries again.
      if (batch.groups.isEmpty) break;
      if (batch.changes.isNotEmpty) {
        final withPhotos = batch.changes.any((c) => c.entity == productPhotoEntity);
        try {
          await t.push(storeId: storeId, deviceId: devId, changes: batch.changes);
        } on SyncException catch (e) {
          // Photos too big for the link within the request timeout: the
          // next attempt sends half as much.
          if (withPhotos && e.kind == SyncErrorKind.network) {
            _photoPushesOk = 0;
            await _setPushBytes(math.max(math.min(minPushBytes, pushBatchBytes), cap ~/ 2));
          }
          rethrow;
        }
        // Back up slowly (a link that failed at twice this size would fail
        // again at once): after [pushGrowAfter] photo batches in a row.
        if (withPhotos && cap < pushBatchBytes && ++_photoPushesOk >= pushGrowAfter) {
          _photoPushesOk = 0;
          await _setPushBytes(math.min(pushBatchBytes, cap * 2));
        }
      }
      final now = DateTime.now();
      await db.transaction(() async {
        for (final g in batch.groups) {
          await (db.update(db.syncOutbox)
                ..where((o) =>
                    o.syncedAt.isNull() &
                    o.entity.equals(g.entity) &
                    o.entityId.equals(g.entityId) &
                    o.seq.isSmallerOrEqualValue(g.last)))
              .write(SyncOutboxCompanion(syncedAt: Value(now)));
        }
        await _del(SyncKeys.pushInflight);
        await _set(SyncKeys.lastPushAt, '${now.millisecondsSinceEpoch}');
      });
      total += batch.changes.length;
    }
    return total;
  }

  /// The pending outbox entities in push order (oldest first, the rows
  /// before the photos), at most [pushBatchSize]: the roots of the next
  /// batch.
  Future<List<QueryRow>> _pushRoots() => db.customSelect(
      'SELECT entity, entity_id, MIN(seq) AS first, MAX(seq) AS last FROM sync_outbox '
      'WHERE synced_at IS NULL GROUP BY entity, entity_id ORDER BY entity = ?, first LIMIT ?',
      variables: [Variable.withString(productPhotoEntity), Variable.withInt(pushBatchSize)]).get();

  Future<int> _pullPageNow() async =>
      _pullPage ??= (int.tryParse(await _get(SyncKeys.pullPage) ?? '') ?? pullBatchSize).clamp(1, pullBatchSize);

  Future<void> _setPullPage(int v) async {
    if (v == _pullPage) return;
    _pullPage = v;
    await _set(SyncKeys.pullPage, '$v');
  }

  Future<int> _pushBytesNow() async => _pushBytes ??= (int.tryParse(await _get(SyncKeys.pushBytes) ?? '') ??
          pushBatchBytes)
      .clamp(math.min(minPushBytes, pushBatchBytes), pushBatchBytes);

  Future<void> _setPushBytes(int v) async {
    if (v == _pushBytes) return;
    _pushBytes = v;
    await _set(SyncKeys.pushBytes, '$v');
  }

  /// Reads and re-encodes the pending photos of the next batch, in push
  /// order, until [cap] bytes of photos are ready (outside any
  /// transaction: see [_EncodedPhoto]). A photo of a deleted or unknown
  /// product is not read ([_preparePush] drops it). Nothing while rows are
  /// pending (they go first, in a batch of their own).
  Future<Map<String, _EncodedPhoto>> _encodePhotos(int cap) async {
    final port = _photos;
    if (port == null) return const {};
    final any = await db.customSelect('SELECT 1 FROM sync_outbox WHERE entity = ? AND synced_at IS NULL LIMIT 1',
        variables: [Variable.withString(productPhotoEntity)]).get();
    if (any.isEmpty) return const {};
    final roots = await _pushRoots();
    if (roots.isEmpty || roots.first.read<String>('entity') != productPhotoEntity) return const {};
    final out = <String, _EncodedPhoto>{};
    var bytes = 0;
    for (final r in roots) {
      if (r.read<String>('entity') != productPhotoEntity) continue;
      if (bytes >= cap) break;
      final id = r.read<String>('entity_id');
      final last = r.read<int>('last');
      if (!SyncPhoto.safeId.hasMatch(id) || !await _photoUploadable(id)) {
        // not read: [_preparePush] marks it (or, if the product came
        // meanwhile, leaves it for the next batch)
        out[id] = _EncodedPhoto(last, failed: true);
        continue;
      }
      try {
        final photo = await port.encode(id);
        _photoReadFailures.remove(id);
        out[id] = _EncodedPhoto(last, photo: photo);
        if (photo != null) bytes += photo.payloadBytes;
      } on SyncPhotoUnusable catch (e) {
        debugPrint('Photo of product $id not sent: $e');
        _photoReadFailures.remove(id);
        out[id] = _EncodedPhoto(last, unusable: true);
      } catch (e) {
        // Temporary (a file locked for a moment) until it fails
        // [maxPhotoReadFailures] syncs in a row (a file it may not read):
        // then «not sent», so the pending count does not stay above 0.
        final f = _photoReadFailures[id];
        final n = f == null ? 1 : (f.sync == _syncNo ? f.n : f.n + 1);
        _photoReadFailures[id] = (sync: _syncNo, n: n);
        debugPrint('Photo of product $id not read now ($n): $e');
        if (n >= maxPhotoReadFailures) {
          _photoReadFailures.remove(id);
          out[id] = _EncodedPhoto(last, unusable: true);
        } else {
          out[id] = _EncodedPhoto(last, failed: true);
        }
      }
    }
    return out;
  }

  /// The product of a photo is in the synced table and not deleted: only
  /// then is its photo uploaded (no orphan photos in the log).
  Future<bool> _photoUploadable(String productId) async => (await db.customSelect(
          'SELECT 1 FROM products WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(productId)]).get())
      .isNotEmpty;

  /// Next batch of collapsed outbox entities with their current rows, or
  /// null when nothing is pending. Assigns versions (reusing those of an
  /// unconfirmed earlier attempt) and records them in `sync_row_versions`.
  ///
  /// The current row is sent, so it may point at a parent created after it
  /// (a product moved to a new category): such pending parents are put into
  /// the batch first, so the server order never has a child before its
  /// parent (spec §9). A photo's parent is its product.
  ///
  /// A batch ends at [pushBatchSize] entities or once its payloads reach
  /// [cap] bytes; photos come from [photos] ([_encodePhotos]): one not
  /// prepared there ends the batch, one saved again meanwhile waits for the
  /// next batch. Rows and photos are never in one batch.
  Future<_PreparedPush?> _preparePush(String devId,
          [Map<String, _EncodedPhoto> photos = const {}, int? cap]) =>
      db.transaction(() async {
        final rows = await _pushRoots();
        if (rows.isEmpty) return null;
        final inflightRaw = await _get(SyncKeys.pushInflight);
        final inflight = inflightRaw == null ? const <String, Object?>{} : jsonDecode(inflightRaw) as Map<String, Object?>;
        final newInflight = <String, Object?>{};
        var hlc = await _hlc();
        final changes = <SyncChange>[];
        final groups = <_Group>[];
        final visited = <String>{};
        final parents = await _parentsMap();
        var bytes = 0;
        var full = false;
        var recorded = false;

        Future<void> add(String entity, String entityId) async {
          if (!visited.add('$entity\u0000$entityId')) return;
          final r = await db.customSelect(
              "SELECT MAX(seq) AS last, MAX(at) AS at, MAX(op IN ('upsert', 'delete')) AS u, MAX(op = 'stat') AS s "
              'FROM sync_outbox WHERE synced_at IS NULL AND entity = ? AND entity_id = ?',
              variables: [Variable.withString(entity), Variable.withString(entityId)]).getSingle();
          final last = r.readNullable<int>('last');
          if (last == null) return; // not pending
          final g = _Group(entity, entityId, last, r.read<int>('at'),
              user: r.read<int>('u') == 1, stat: r.read<int>('s') == 1);
          Map<String, Object?>? payload;
          if (g.entity == productPhotoEntity && _photos != null) {
            final prepared = photos[g.entityId];
            if (prepared == null) {
              full = true; // the photos ready for this batch are used up
              return;
            }
            if (!await _photoUploadable(g.entityId)) {
              groups.add(g); // no orphan upload: marked, nothing sent
              return;
            }
            if (prepared.last != g.last || prepared.failed) return; // next batch / next sync
            if (prepared.unusable) {
              groups.add(g);
              await _record(_Conflict(SyncConflictKind.rejected, productPhotoEntity, g.entityId,
                  SyncConflictPayload.photoNotSent(name: await _productName(g.entityId))));
              recorded = true;
              return;
            }
            await add('products', g.entityId); // a pending product goes first
            payload = prepared.photo?.toPayload();
            groups.add(g);
          } else if (g.entity == settingsTable) {
            groups.add(g);
            if (isLocalSettingKey(g.entityId)) return;
            final s = await db
                .customSelect('SELECT key, value FROM settings WHERE key = ?', variables: [Variable.withString(g.entityId)])
                .getSingleOrNull();
            payload = s == null ? null : await _sanitize(g.entity, g.entityId, Map<String, Object?>.from(s.data));
          } else if (syncedTables.contains(g.entity)) {
            final s = await db
                .customSelect('SELECT * FROM ${g.entity} WHERE id = ?', variables: [Variable.withString(g.entityId)])
                .getSingleOrNull();
            payload = s == null ? null : await _sanitize(g.entity, g.entityId, Map<String, Object?>.from(s.data));
            if (payload != null) {
              for (final fk in parents[g.entity] ?? const <_Fk>[]) {
                final v = payload[fk.column];
                if (v is String && syncedTables.contains(fk.table)) await add(fk.table, v);
              }
              // The document an effect row belongs to (no FK) goes first
              // too: another register never holds a reversal / count
              // correction while the document still says «posted» / «draft».
              final soft = _docOfEffect[(g.entity, payload['ref_type'])];
              final ref = payload['ref_id'];
              if (soft != null && ref is String) await add(soft, ref);
            }
            groups.add(g);
          } else {
            groups.add(g);
            return; // not synced (stale outbox entry): just mark it
          }
          final prev = inflight[g.key];
          String changeId;
          int version;
          if (prev is Map && prev['last'] == g.last) {
            changeId = prev['id'] as String;
            version = (prev['v'] as num).toInt();
          } else {
            changeId = _uuid.v4();
            // A photo queued without an edit time ([_enqueuePhotos] seed):
            // the lowest version, every person's photo is newer.
            version = g.entity == productPhotoEntity && g.at == 0
                ? photoSeedVersion
                : math.min(math.max(g.at, hlc + 1), maxSyncVersion);
          }
          if (version > hlc) hlc = version;
          newInflight[g.key] = {'id': changeId, 'v': version, 'last': g.last};
          final parts = payload == null
              ? const [_Part.user]
              : [if (g.user) _Part.user, if (g.stat) _Part.stat];
          if (payload != null && statColumns.containsKey(g.entity) && parts.length == 1) {
            payload[syncPartsKey] = parts.single == _Part.user ? 'u' : 's';
          }
          changes.add(SyncChange(
            changeId: changeId,
            entity: g.entity,
            entityId: g.entityId,
            op: payload == null ? SyncOp.delete : SyncOp.upsert,
            version: version,
            deviceId: devId,
            payload: payload,
          ));
          bytes += payloadSize(payload);
          for (final p in parts) {
            await db.into(db.syncRowVersions).insertOnConflictUpdate(SyncRowVersionsCompanion.insert(
                entity: _versionKey(g.entity, p), entityId: g.entityId, version: version, deviceId: devId));
          }
        }

        final limit = cap ?? pushBatchBytes;
        var rowRoots = false;
        for (final r in rows) {
          if (full || (changes.isNotEmpty && bytes >= limit)) break;
          final entity = r.read<String>('entity');
          // Rows go up in batches of their own, photos after them.
          if (entity == productPhotoEntity && rowRoots) break;
          if (entity != productPhotoEntity) rowRoots = true;
          await add(entity, r.read<String>('entity_id'));
        }
        await _set(SyncKeys.hlc, '$hlc');
        await _set(SyncKeys.pushInflight, jsonEncode(newInflight));
        return _PreparedPush(changes, groups, recorded: recorded);
      });

  /// Approximate bytes of a change payload on the wire (strings by length,
  /// other values 8): what [pushBatchBytes] / [pullPageBytes] count.
  @visibleForTesting
  static int payloadSize(Map<String, Object?>? payload) {
    if (payload == null) return 0;
    var n = 2;
    for (final e in payload.entries) {
      final v = e.value;
      n += e.key.length + 4 + (v is String ? v.length : 8);
    }
    return n;
  }

  /// The product's name for a conflict text (its id when it is not here).
  Future<String> _productName(String id) async =>
      (await db.customSelect('SELECT name FROM products WHERE id = ?', variables: [Variable.withString(id)])
              .getSingleOrNull())
          ?.read<String>('name') ??
      id;

  /// Postgres refuses U+0000 in jsonb text (the push would fail forever on
  /// that row): strips it from the payload and from the local row (with the
  /// triggers suppressed), so every register keeps the same text.
  Future<Map<String, Object?>> _sanitize(String entity, String id, Map<String, Object?> payload) async {
    final dirty = [
      for (final e in payload.entries)
        if (e.value is String && (e.value! as String).contains('\u0000')) e.key,
    ];
    if (dirty.isEmpty) return payload;
    for (final k in dirty) {
      payload[k] = (payload[k]! as String).replaceAll('\u0000', '');
    }
    await db.withSyncSuppressed(() async {
      if (entity == settingsTable) {
        await db.customStatement('UPDATE settings SET value = ? WHERE key = ?', [payload['value'], id]);
      } else {
        await db.customStatement('UPDATE $entity SET ${dirty.map((k) => '"$k" = ?').join(', ')} WHERE id = ?',
            [for (final k in dirty) payload[k], id]);
      }
    });
    return payload;
  }

  // ---------------------------------------------------------------- pull

  Future<void> _pull(SyncTransport t, String storeId, String devId, SyncReport report) async {
    var cursor = await pullCursor();
    while (true) {
      final max = await _pullPageNow();
      final PullResult page;
      try {
        page = await t.pull(storeId: storeId, since: cursor, max: max);
      } on SyncException catch (e) {
        // A page too big for the link within the request timeout (photos):
        // the next attempt asks for a quarter, also after a restart.
        if (e.kind == SyncErrorKind.network) await _setPullPage(math.max(1, max ~/ 4));
        rethrow;
      }
      if (page.changes.isEmpty) break;
      for (final part in applyParts(page.changes)) {
        await _applyBatch(part, devId, report);
      }
      report.pulled += page.changes.length;
      cursor = page.lastSeq ?? cursor;
      await _setPullPage(_nextPullPage(max, page.changes));
      if (page.changes.length < max) break;
    }
  }

  /// [page] in apply transactions (in order, each advancing the cursor to
  /// its last change) of at most [photosPerApply] photo changes; rows do
  /// not count.
  @visibleForTesting
  static List<List<SyncChange>> applyParts(List<SyncChange> page) {
    final out = <List<SyncChange>>[];
    var cur = <SyncChange>[];
    var photos = 0;
    for (final c in page) {
      if (c.entity == productPhotoEntity) {
        if (photos == photosPerApply) {
          out.add(cur);
          cur = [];
          photos = 0;
        }
        photos++;
      }
      cur.add(c);
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  /// Size of the page after a page of [max] that brought [page]: smaller
  /// when its payloads exceeded [pullPageBytes] (photos), else back up
  /// towards [pullBatchSize].
  int _nextPullPage(int max, List<SyncChange> page) {
    var bytes = 0;
    for (final c in page) {
      bytes += payloadSize(c.payload);
    }
    if (bytes > pullPageBytes) {
      return math.min(pullBatchSize, math.max(minPullPage, (max * pullPageBytes / bytes).floor()));
    }
    return math.min(pullBatchSize, math.max(max * 2, minPullPage));
  }

  /// Once per database (see [SyncKeys.photoCatchUp]): the photo changes of
  /// the whole log, which a register released before photo sync skipped
  /// while its pull cursor moved past them, are read through
  /// [EntityLogReader] page by page and applied (the newest per product of
  /// each page; LWW makes the order of the pages irrelevant), without
  /// moving the pull cursor. The place is saved after every page
  /// ([SyncKeys.photoCatchUpAt]) and the end of the log once reached
  /// ([SyncKeys.photoLogRead]), so a failed page or sync continues instead
  /// of reading the log again. Then this register's own photos the store
  /// does not know are queued (that step alone is retried while the photos
  /// cannot be listed). Not needed after a pull from seq 0 ([fullPull]).
  /// Runs after the push; true when photos were queued (pushed at once).
  Future<bool> _photoCatchUp(SyncTransport t, String storeId, String devId, SyncReport report,
      {required bool fullPull}) async {
    if (_photos == null || await _get(SyncKeys.photoCatchUp) != null) return false;
    if (fullPull) await _set(SyncKeys.photoLogRead, '1');
    if (await _get(SyncKeys.photoLogRead) == null) {
      final reader = t is EntityLogReader ? t as EntityLogReader : null;
      if (reader != null) {
        final at = await _get(SyncKeys.photoCatchUpAt);
        String? after = at == null || at.isEmpty ? null : at;
        while (true) {
          final page = await reader.changesOfEntity(storeId, productPhotoEntity, after: after, max: photoCatchUpPage);
          final newest = <String, SyncChange>{};
          for (final c in page.changes) {
            if (c.entity != productPhotoEntity) continue;
            final cur = newest[c.entityId];
            if (cur == null ||
                c.version > cur.version ||
                (c.version == cur.version && c.deviceId.compareTo(cur.deviceId) > 0)) {
              newest[c.entityId] = c;
            }
          }
          if (newest.isNotEmpty) await _applyBatch(newest.values.toList(), devId, report, advanceCursor: false);
          after = page.next;
          if (after == null) break;
          await _set(SyncKeys.photoCatchUpAt, after);
        }
      }
      await db.transaction(() async {
        await _set(SyncKeys.photoLogRead, '1');
        await _del(SyncKeys.photoCatchUpAt);
      });
    }
    final ids = await _photoIds();
    if (ids == null) return false; // only the listing is tried again
    await db.transaction(() async {
      await _enqueuePhotos(ids, unknownOnly: true, seed: true);
      await _set(SyncKeys.photoCatchUp, '1');
      await _del(SyncKeys.photoLogRead);
    });
    return ids.isNotEmpty;
  }

  /// Once per database (see [SyncKeys.imeiCatchUp]): the IMEI changes of
  /// the whole log, which a register on 1.1.8 skipped while its pull cursor
  /// moved past them, read through [EntityLogReader] — every `imei_units`
  /// page first, then every `imei_events` page (an event's unit is here
  /// before it) — and applied page by page through the normal apply (LWW,
  /// parked parents, caches recomputed), without moving the pull cursor.
  /// Whole pages: no «newest per row» shortcut, a unit's user and stat parts
  /// have their own versions. The place is saved after every page
  /// ([SyncKeys.imeiCatchUpAt]), so an interrupted catch-up continues; the
  /// key is set only after both entities. Not needed after a pull from seq 0
  /// ([fullPull]). Without an entity reader it waits (nothing is lost: the
  /// key stays unset).
  ///
  /// The pages come in change-id order, not in the order things happened:
  /// a page can hold a phone's sale without its receipt. So no page judges
  /// the IMEI anomalies (neither do pulls before the catch-up is done: an
  /// event parked for its unit is applied with the units page); they are
  /// judged once over every unit, with the key ([_imeiConflictsOf]).
  /// Runs after the push; true when it ran (anything it owes is pushed).
  Future<bool> _imeiCatchUp(SyncTransport t, String storeId, String devId, SyncReport report,
      {required bool fullPull}) async {
    if (await _get(SyncKeys.imeiCatchUp) != null) return false;
    if (!fullPull) {
      final reader = t is EntityLogReader ? t as EntityLogReader : null;
      if (reader == null) return false;
      final at = await _get(SyncKeys.imeiCatchUpAt) ?? '';
      final bar = at.indexOf('|');
      var index = (bar < 0 ? null : int.tryParse(at.substring(0, bar))) ?? 0;
      String? after = bar < 0 || bar == at.length - 1 ? null : at.substring(bar + 1);
      if (index < 0 || index >= imeiTables.length) (index, after) = (0, null);
      for (var i = index; i < imeiTables.length; i++) {
        final entity = imeiTables[i];
        var cursor = i == index ? after : null;
        while (true) {
          final page = await reader.changesOfEntity(storeId, entity, after: cursor, max: imeiCatchUpPage);
          final changes = [for (final c in page.changes) if (c.entity == entity) c];
          if (changes.isNotEmpty) await _applyBatch(changes, devId, report, advanceCursor: false);
          cursor = page.next;
          if (cursor == null) break;
          await _set(SyncKeys.imeiCatchUpAt, '$i|$cursor');
        }
        if (i + 1 < imeiTables.length) await _set(SyncKeys.imeiCatchUpAt, '${i + 1}|');
      }
    }
    final conflicts = <_Conflict>[];
    await db.transaction(() async {
      conflicts.addAll(await _imeiConflictsOf(null));
      for (final k in conflicts) {
        await _record(k);
      }
      await _set(SyncKeys.imeiCatchUp, '1');
      await _del(SyncKeys.imeiCatchUpAt);
    });
    report.conflicts += conflicts.length;
    if (conflicts.isNotEmpty) {
      db.notifyUpdates({const TableUpdate('notifications'), const TableUpdate('sync_conflicts')});
    }
    return true;
  }

  /// The pull cursor moved without this build ([SyncKeys.pullCursorSeen]):
  /// an older build pulled here and skipped the IMEI and photo changes, so
  /// both catch-ups run again (from their first page).
  Future<void> _catchUpAgainAfterOlderBuild() async {
    final cursor = await _get(SyncKeys.pullCursor);
    if (await _get(SyncKeys.pullCursorSeen) == cursor) return;
    await db.transaction(() async {
      for (final k in [
        SyncKeys.imeiCatchUp,
        SyncKeys.imeiCatchUpAt,
        SyncKeys.photoCatchUp,
        SyncKeys.photoCatchUpAt,
        SyncKeys.photoLogRead,
      ]) {
        await _del(k);
      }
      await _set(SyncKeys.pullCursorSeen, cursor ?? '0');
    });
  }

  Future<void> _reidentifyIfPending(SyncTransport t, String storeId, SyncReport report) async {
    if (await _get(SyncKeys.reidentifyPending) == '1') await _reidentify(t, storeId, report);
  }

  /// This file is a restored backup or a copy of a register that kept
  /// working (the server has changes of this device id the file did not
  /// know). Those changes were applied like anyone's; from now on this
  /// database is a register of its own: new device id and code, so its
  /// documents never reuse numbers of the original (D-025).
  ///
  /// The open shifts with the old code stay this database's current shift
  /// ([AppDatabase.ownShiftsSettingKey], device-local): after a restore the
  /// drawer's cash is in that shift. The rows themselves keep their code —
  /// for a copy whose original still works the shift is the original's too,
  /// and re-coding it would take it away from that register.
  Future<void> _reidentify(SyncTransport t, String storeId, SyncReport report) async {
    final id = _uuid.v4();
    final reg = await t.registerDevice(storeId: storeId, deviceId: id, name: deviceName);
    final old = await db.deviceCode();
    await db.transaction(() async {
      await _set(SyncKeys.deviceId, id);
      await db.setSetting(deviceCodeSettingKey, reg.code);
      if (old != null) {
        final open = await db.customSelect("SELECT id FROM shifts WHERE status = 'open' AND device_code = ?",
            variables: [Variable.withString(old)]).get();
        final own = {
          ...AppDatabase.parseOwnShifts(await db.getSetting(AppDatabase.ownShiftsSettingKey)),
          for (final r in open) r.read<String>('id'),
        };
        if (own.isNotEmpty) await db.setSetting(AppDatabase.ownShiftsSettingKey, own.join(','));
      }
      await _del(SyncKeys.pushInflight);
      await _del(SyncKeys.reidentifyPending);
      await _record(_Conflict(
          SyncConflictKind.identity, 'devices', id, SyncConflictPayload.identity(oldCode: old, newCode: reg.code)));
    });
    report.reidentified = true;
    db.notifyUpdates({
      const TableUpdate('notifications'),
      const TableUpdate('sync_conflicts'),
      const TableUpdate(settingsTable),
    });
  }

  final _columnsCache = <String, Map<String, _Col>>{};
  Map<String, List<({String table, String column})>>? _referencedBy;
  Map<String, List<_Fk>>? _parentsOf;

  Future<Map<String, _Col>> _columnInfo(String table) async => _columnsCache[table] ??= {
        for (final r in await db.customSelect('PRAGMA table_info($table)').get())
          r.read<String>('name'): _Col(
            r.read<String>('type').toUpperCase(),
            notNull: r.read<int>('notnull') == 1,
            hasDefault: r.data['dflt_value'] != null,
          ),
      };

  /// Checks (and normalises) the values of a remote row against the local
  /// columns before they are bound: only scalars of the column's type (a
  /// whole double is taken for an integer column, a JSON boolean as 0/1),
  /// no null in a NOT NULL column, and on insert every required column.
  /// SQLite would store `'abc'` in an INTEGER column, and every typed read
  /// of the table would then fail. Throws [_Rejected].
  static void _validate(Map<String, _Col> cols, Map<String, Object?> data, {required bool insert}) {
    for (final k in data.keys.toList()) {
      final col = cols[k]!;
      var v = data[k];
      if (v is bool) v = data[k] = v ? 1 : 0;
      if (v == null) {
        if (col.notNull) throw const _Rejected();
        continue;
      }
      if (v is! String && v is! num) throw const _Rejected();
      final t = col.type;
      if (t.contains('INT')) {
        if (v is double) {
          if (!v.isFinite || v != v.truncateToDouble()) throw const _Rejected();
          data[k] = v.toInt();
        } else if (v is! int) {
          throw const _Rejected();
        }
      } else if (t.contains('REAL') || t.contains('FLOA') || t.contains('DOUB')) {
        if (v is! num || (v is double && !v.isFinite)) throw const _Rejected();
      } else if (t.contains('CHAR') || t.contains('CLOB') || t.contains('TEXT')) {
        if (v is! String) throw const _Rejected();
      }
    }
    if (insert) {
      for (final e in cols.entries) {
        if (e.value.notNull && !e.value.hasDefault && data[e.key] == null) throw const _Rejected();
      }
    }
  }

  /// A failure of one remote change that means «this change cannot be
  /// stored here» (skip it), not «this database cannot write» (retry later).
  static bool _rejectable(Object e) {
    final cause = e is DriftRemoteException ? e.remoteCause : e;
    if (cause is _Rejected || cause is ArgumentError || cause is TypeError || cause is FormatException) return true;
    if (cause is SqliteException) {
      // busy, locked, out of memory, I/O, corrupt, full, cannot open
      const local = {5, 6, 7, 10, 11, 13, 14};
      return !local.contains(cause.resultCode & 0xff);
    }
    return false;
  }

  /// Pushes the local rows that lost a collision in this page ([_Owed]),
  /// unless a newer change of that row was applied after it.
  Future<void> _enqueueOwed(List<_Owed> owed) async {
    for (final o in owed) {
      if (!await _exists(o.table, o.id)) continue;
      final v = await (db.select(db.syncRowVersions)
            ..where((r) => r.entity.equals(o.table) & r.entityId.equals(o.id)))
          .getSingleOrNull();
      if (v != null && v.version >= o.at) continue;
      await db.customStatement(
          "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES (?, ?, 'upsert', ?)", [o.table, o.id, o.at]);
    }
  }

  /// parent table → (child table, FK column) over the synced tables.
  Future<Map<String, List<({String table, String column})>>> _fkMap() async {
    final cached = _referencedBy;
    if (cached != null) return cached;
    final out = <String, List<({String table, String column})>>{};
    for (final child in syncedTables) {
      for (final r in await db.customSelect('PRAGMA foreign_key_list($child)').get()) {
        out.putIfAbsent(r.read<String>('table'), () => []).add((table: child, column: r.read<String>('from')));
      }
    }
    return _referencedBy = out;
  }

  /// child table → its foreign keys (column → parent table/column).
  Future<Map<String, List<_Fk>>> _parentsMap() async {
    final cached = _parentsOf;
    if (cached != null) return cached;
    final out = <String, List<_Fk>>{};
    for (final child in syncedTables) {
      for (final r in await db.customSelect('PRAGMA foreign_key_list($child)').get()) {
        out.putIfAbsent(child, () => []).add(
            _Fk(r.read<String>('from'), r.read<String>('table'), r.readNullable<String>('to') ?? 'id'));
      }
    }
    return _parentsOf = out;
  }

  /// Every non-null FK value among [keys] of [data] exists locally.
  Future<bool> _parentsPresent(String table, Map<String, Object?> data, Iterable<String> keys) async {
    final fks = (await _parentsMap())[table];
    if (fks == null) return true;
    final ks = keys.toSet();
    for (final fk in fks) {
      if (!ks.contains(fk.column)) continue;
      final v = data[fk.column];
      if (v == null) continue;
      if (fk.table == table && v == data['id']) continue;
      final hit = await db
          .customSelect('SELECT 1 FROM ${fk.table} WHERE "${fk.to}" = ? LIMIT 1', variables: [Variable(v)]).get();
      if (hit.isEmpty) return false;
    }
    return true;
  }

  Future<List<SyncChange>> _loadParked() async {
    final raw = await _get(SyncKeys.parked);
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List) SyncChange.fromJson(Map<String, Object?>.from(e as Map)),
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> _saveParked(List<SyncChange> list) =>
      list.isEmpty ? _del(SyncKeys.parked) : _set(SyncKeys.parked, jsonEncode([for (final c in list) c.toJson()]));

  /// Remote changes waiting for their parent rows.
  Future<int> parkedCount() async => (await _loadParked()).length;

  /// Applies one pull page in one transaction (spec §9), advancing the cursor
  /// in the same transaction. A change whose parent row is not here yet (it
  /// comes later, or a register sent the child first) is parked and retried
  /// with the next pages instead of failing the page forever. A change of
  /// this device id newer than the local row sets
  /// [SyncKeys.reidentifyPending] in the same transaction (see
  /// [_reidentify]).
  ///
  /// The photo catch-up applies changes without [advanceCursor] (they are
  /// not a page of the seq order).
  Future<void> _applyBatch(List<SyncChange> page, String devId, SyncReport report, {bool advanceCursor = true}) async {
    final touched = <String, Set<String>>{};
    // Tables written without an id in [touched] (an update of `updated_at`
    // only, a hard delete): their live queries are told as well.
    final written = <String>{};
    var changed = const <AggregateMismatch>[];
    final conflicts = <_Conflict>[];
    final flags = _ApplyFlags();
    final owed = <_Owed>[];
    await db.withSyncSuppressed(() async {
      await db.customStatement('PRAGMA defer_foreign_keys = ON');
      var hlc = await _hlc();
      var deferred = <SyncChange>[];
      // Each change in its own savepoint: one this database cannot store
      // (wrong value type, missing column, broken constraint — a broken or
      // newer client, or a hand-made push) is rolled back alone, recorded
      // and skipped, so it never blocks the pull, the cursor or the push.
      Future<bool> run(SyncChange c) async {
        final conflictMark = conflicts.length, owedMark = owed.length, ownNewer = flags.ownNewer;
        await db.customStatement('SAVEPOINT sync_change');
        _Outcome outcome;
        try {
          if (c.version < 0 || c.version > maxSyncVersion) throw const _Rejected();
          outcome = await _applyOne(c, devId, touched, written, conflicts, flags, owed);
          await db.customStatement('RELEASE sync_change');
        } on Object catch (e) {
          if (!_rejectable(e)) rethrow;
          await db.customStatement('ROLLBACK TO sync_change');
          await db.customStatement('RELEASE sync_change');
          final payload = c.entity == productPhotoEntity
              ? SyncConflictPayload.photoRejected(name: await _productName(c.entityId))
              : SyncConflictPayload.rejected(entity: c.entity, id: c.entityId);
          conflicts
            ..length = conflictMark
            ..add(_Conflict(SyncConflictKind.rejected, c.entity, c.entityId, payload));
          owed.length = owedMark;
          flags.ownNewer = ownNewer;
          report.rejected++;
          return false;
        }
        switch (outcome) {
          case _Outcome.applied:
            report.applied++;
          case _Outcome.skipped:
            report.skipped++;
          case _Outcome.deferred:
            deferred.add(c);
        }
        return true;
      }

      for (final c in await _loadParked()) {
        await run(c);
      }
      for (var i = 0; i < page.length; i++) {
        final c = page[i];
        final hook = debugBeforeApply;
        if (hook != null) await hook(i, c);
        if (await run(c) && c.version > hlc) hlc = c.version;
      }
      // Parents that came later in the page: retry until nothing moves.
      while (deferred.isNotEmpty) {
        final again = deferred;
        deferred = [];
        for (final c in again) {
          await run(c);
        }
        if (deferred.length == again.length) break;
      }
      await _saveParked(deferred);
      report.parked = deferred.length;
      await _trimDraftOrderLines(touched);
      await _enqueueOwed(owed);
      changed = await SyncAggregates.recompute(db, touched);
      conflicts.addAll(await _negativeConflicts(changed));
      conflicts.addAll(await _returnConflicts(touched));
      conflicts.addAll(await _voidRedeemConflicts(touched));
      // IMEI anomalies only on whole histories (see [_imeiCatchUp]).
      if (await _get(SyncKeys.imeiCatchUp) != null) conflicts.addAll(await _imeiConflicts(touched));
      for (final k in conflicts) {
        await _record(k);
      }
      report.conflicts += conflicts.length;
      if (flags.ownNewer) await _set(SyncKeys.reidentifyPending, '1');
      await _set(SyncKeys.hlc, '$hlc');
      if (advanceCursor) {
        await _set(SyncKeys.pullCursor, '${page.last.seq ?? 0}');
        await _set(SyncKeys.pullCursorSeen, '${page.last.seq ?? 0}');
        await _set(SyncKeys.lastPullAt, '${DateTime.now().millisecondsSinceEpoch}');
      }
    });
    // Only the tables this part wrote: a page of this register's own echoes
    // (every change skipped) or of photos wakes no product, sale or report
    // query on screen — each of them reads thousands of rows again.
    final updates = <TableUpdate>{
      for (final t in touched.keys) TableUpdate(t),
      for (final t in written) TableUpdate(t),
      // caches recompute rewrote (the owners of touched children)
      for (final m in changed) TableUpdate(m.table),
      if (flags.settingsChanged) const TableUpdate(settingsTable),
      if (conflicts.isNotEmpty) ...{const TableUpdate('notifications'), const TableUpdate('sync_conflicts')},
    };
    if (updates.isNotEmpty) db.notifyUpdates(updates);
  }

  /// Parts an upsert carries ([syncPartsKey]; tables without stat columns
  /// have only the user part).
  Set<_Part> _partsOf(SyncChange c) {
    if (!statColumns.containsKey(c.entity)) return const {_Part.user};
    return switch (c.payload?[syncPartsKey]) {
      'u' => const {_Part.user},
      's' => const {_Part.stat},
      _ => const {_Part.user, _Part.stat},
    };
  }

  /// One remote change. Own changes go through the same LWW: normally the
  /// local row already has that version and they are skipped; a newer one
  /// means this file was restored or copied ([_ApplyFlags.ownNewer]).
  Future<_Outcome> _applyOne(SyncChange c, String devId, Map<String, Set<String>> touched, Set<String> written,
      List<_Conflict> conflicts, _ApplyFlags flags, List<_Owed> owed) async {
    final isSettings = c.entity == settingsTable;
    if (c.entity == productPhotoEntity) return _applyPhoto(c, c.deviceId == devId, flags, conflicts);
    if (!isSettings && !syncedTables.contains(c.entity)) return _Outcome.skipped; // a table this build does not know
    if (isSettings && isLocalSettingKey(c.entityId)) return _Outcome.skipped;
    final own = c.deviceId == devId;
    if (c.op == SyncOp.delete && c.entity == 'purchase_order_items' && await _lineOfWinningRevision(c.entityId)) {
      // Only a draft save deletes order lines, and every save writes a new
      // `lines_rev`. A deleted line that still has the header's revision
      // was deleted by a save that lost (to a newer save or to the order
      // being sent / received meanwhile, see [initialStatus]): keep it and
      // send it again, so the register that deleted it gets it back.
      await db.customStatement(
          "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('purchase_order_items', ?, 'upsert', $sqlNowMs)",
          [c.entityId]);
      return _Outcome.skipped;
    }
    if (isSettings || c.op == SyncOp.delete) {
      if (await _localWins(c, _Part.user)) return _Outcome.skipped;
      if (isSettings) {
        if (c.op == SyncOp.delete) {
          await db.customStatement('DELETE FROM settings WHERE key = ?', [c.entityId]);
        } else {
          final v = c.payload?['value'];
          if (v != null && v is! String && v is! num) throw const _Rejected();
          await db.customStatement(
              'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [c.entityId, '${c.payload?['value'] ?? ''}']);
        }
        flags.settingsChanged = true;
      } else {
        await _applyDelete(c, touched, written);
      }
      await _won(c, const [_Part.user]);
      if (own) flags.ownNewer = true;
      return _Outcome.applied;
    }

    final table = c.entity;
    final cols = await _columnInfo(table);
    final data = <String, Object?>{
      for (final e in (c.payload ?? const {}).entries)
        if (cols.containsKey(e.key)) e.key: e.value,
    };
    data['id'] = c.entityId;
    final row = (await db
            .customSelect('SELECT * FROM $table WHERE id = ?', variables: [Variable.withString(c.entityId)])
            .getSingleOrNull())
        ?.data;
    _validate(cols, data, insert: row == null);

    if (row == null) {
      // New here (or deleted here later: then the delete's version wins).
      if (await _localWins(c, _Part.user)) return _Outcome.skipped;
      if (!await _parentsPresent(table, data, data.keys)) return _Outcome.deferred;
      final changedLocal = await _resolveUnique(c, data, conflicts, owed);
      if (changedLocal != null) touched.putIfAbsent(table, () => {}).add(changedLocal);
      final keys = data.keys.toList();
      await db.customStatement(
          'INSERT INTO $table (${keys.map((k) => '"$k"').join(', ')}) VALUES (${List.filled(keys.length, '?').join(', ')})',
          [for (final k in keys) data[k]]);
      touched.putIfAbsent(table, () => {}).add(c.entityId);
      await _won(c, [_Part.user, if (statColumns.containsKey(table)) _Part.stat]);
      if (own) flags.ownNewer = true;
      return _Outcome.applied;
    }

    // Existing row: the user part and the stat part are merged on their own
    // versions; cached columns are never taken (recomputed after the page).
    final parts = _partsOf(c);
    var userWin = parts.contains(_Part.user) && !await _localWins(c, _Part.user);
    final initial = initialStatus[table];
    if (initial != null && parts.contains(_Part.user) && data.containsKey('status')) {
      // A document never returns to its initial status: an edit made while
      // it was still a draft loses to the order being sent / received /
      // cancelled on another register, whatever the versions say.
      final localInitial = row['status'] == initial, incomingInitial = data['status'] == initial;
      if (!localInitial && incomingInitial) userWin = false;
      if (localInitial && !incomingInitial) userWin = true;
    }
    final statWin = parts.contains(_Part.stat) && !await _localWins(c, _Part.stat);
    final stat = statColumns[table] ?? const <String>{};
    final cached = cachedColumns[table] ?? const <String>{};
    final statusSet = statStatuses[table];
    final bothInSet = statusSet != null && statusSet.contains(row['status']) && statusSet.contains(data['status']);
    final set = <String, Object?>{};
    String? changedLocal;
    if (userWin) {
      final keys = [
        for (final k in data.keys)
          if (k != 'id' && k != 'updated_at' && !stat.contains(k) && !(k == 'status' && bothInSet)) k,
      ];
      if (!await _parentsPresent(table, data, keys)) return _Outcome.deferred;
      changedLocal = await _resolveUnique(c, data, conflicts, owed);
      for (final k in keys) {
        set[k] = data[k];
      }
    }
    if (statWin) {
      for (final k in stat) {
        if (!cached.contains(k) && data.containsKey(k)) set[k] = data[k];
      }
      if (bothInSet) set['status'] = data['status'];
    }
    // A void is irreversible: whichever register voided, the row stays
    // voided, whatever the versions say.
    final sticky = stickyStatus[table];
    if (sticky != null) {
      if (row['status'] == sticky.value) {
        if (set.containsKey('status') && set['status'] != sticky.value) {
          for (final k in sticky.columns) {
            set.remove(k);
          }
          // The newer change wins the rest of the row and supersedes a
          // pending local edit — possibly the very void / reversal /
          // completion that made the row sticky here: send the row again,
          // or the other registers never learn it.
          owed.add(_Owed(table, c.entityId, c.version + 1));
        } else if (table == 'gift_card_sales' &&
            data['status'] == sticky.value &&
            data['void_shift_id'] != null &&
            row['void_shift_id'] != null &&
            data['void_shift_id'] != row['void_shift_id']) {
          // Voided on two registers: one void is kept (LWW), but both gave
          // the money back; the other shift's report does not show it.
          final lost = set.containsKey('void_shift_id') ? row['void_shift_id'] : data['void_shift_id'];
          conflicts.add(await _doubleVoidConflict(c.entityId, row, lost! as String));
        }
      } else if (data['status'] == sticky.value) {
        for (final k in sticky.columns) {
          if (data.containsKey(k)) set[k] = data[k];
        }
      }
    }
    final upd = data['updated_at'];
    final localUpd = row['updated_at'];
    // The latest write anywhere (independent of the order of arrival); a
    // local value that is already as late stays as it is, so nothing is
    // written for it (this register's own echoes come back on every pull).
    final laterUpd = upd != null && !(upd is int && localUpd is int && upd <= localUpd);
    final assignments = [
      for (final k in set.keys) '"$k" = ?',
      if (laterUpd) 'updated_at = max(updated_at, ?)',
    ];
    if (assignments.isNotEmpty) {
      await db.customStatement('UPDATE $table SET ${assignments.join(', ')} WHERE id = ?',
          [...set.values, if (laterUpd) upd, c.entityId]);
      written.add(table);
    }
    if (changedLocal != null) touched.putIfAbsent(table, () => {}).add(changedLocal);
    if (set.isNotEmpty) touched.putIfAbsent(table, () => {}).add(c.entityId);
    if (!userWin && !statWin) return _Outcome.skipped;
    final hadPending = (userWin && await _pendingAt(table, c.entityId, _Part.user) != null) ||
        (statWin && await _pendingAt(table, c.entityId, _Part.stat) != null);
    await _won(c, [if (userWin) _Part.user, if (statWin) _Part.stat]);
    if (own) flags.ownNewer = true;
    if (hadPending &&
        upd is int &&
        localUpd is int &&
        localUpd > upd &&
        await _pendingAt(table, c.entityId, _Part.user) == null &&
        await _pendingAt(table, c.entityId, _Part.stat) == null) {
      // The superseded local edit was never pushed, but it left a later
      // `updated_at` here (merged as the maximum everywhere): send the row
      // (now the winner's values) once more, or this register keeps a
      // different `updated_at` from all the others.
      await db.customStatement('INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES (?, ?, ?, $sqlNowMs)',
          [table, c.entityId, statColumns.containsKey(table) ? 'stat' : 'upsert']);
    }
    return _Outcome.applied;
  }

  /// A product photo from another register (or an own one, see [_applyOne]):
  /// checked first like a row ([SyncPhoto.fromPayload]; a broken one is
  /// rejected alone by the caller's savepoint), then the same LWW as a row's
  /// user part (a newer local photo, pushed or pending, wins), then written
  /// through the photo store, which refreshes the tiles on screen. Without a
  /// photo store it is skipped like an unknown entity.
  ///
  /// A photo that cannot be written here (a locked or read-only file, a
  /// full disk or browser storage) is skipped alone with a conflict: the
  /// page — its rows, the cursor — and the push go on. A photo of the
  /// product being saved here right now is skipped: the local one is newer
  /// and is sent next ([SyncPhotoPort.store]).
  Future<_Outcome> _applyPhoto(SyncChange c, bool own, _ApplyFlags flags, List<_Conflict> conflicts) async {
    final port = _photos;
    if (port == null) return _Outcome.skipped;
    if (!SyncPhoto.safeId.hasMatch(c.entityId)) throw const _Rejected();
    final photo = c.op == SyncOp.delete ? null : SyncPhoto.fromPayload(c.payload);
    if (await _localWins(c, _Part.user)) return _Outcome.skipped;
    final bool written;
    try {
      written = photo == null ? await port.remove(c.entityId) : await port.store(c.entityId, photo);
    } catch (e) {
      debugPrint('Photo of product ${c.entityId} not saved here: $e');
      conflicts.add(_Conflict(SyncConflictKind.rejected, productPhotoEntity, c.entityId,
          SyncConflictPayload.photoNotSaved(name: await _productName(c.entityId))));
      return _Outcome.skipped;
    }
    if (!written) return _Outcome.skipped;
    await _won(c, const [_Part.user]);
    if (own) flags.ownNewer = true;
    return _Outcome.applied;
  }

  /// Records the versions of the parts [c] won and drops the pending local
  /// edits of those parts (superseded).
  Future<void> _won(SyncChange c, List<_Part> parts) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final p in parts) {
      await db.into(db.syncRowVersions).insertOnConflictUpdate(SyncRowVersionsCompanion.insert(
          entity: _versionKey(c.entity, p), entityId: c.entityId, version: c.version, deviceId: c.deviceId));
      await db.customStatement(
          'UPDATE sync_outbox SET synced_at = ? WHERE synced_at IS NULL AND entity = ? AND entity_id = ? '
          'AND op IN ${_opsOf(p)}',
          [now, c.entity, c.entityId]);
    }
  }

  /// LWW of one part (spec §3): the local row wins when its version is
  /// higher (ties by device id), or when it has an unpushed local edit of
  /// that part newer than the remote version.
  Future<bool> _localWins(SyncChange c, _Part part) async {
    final v = await (db.select(db.syncRowVersions)
          ..where((r) => r.entity.equals(_versionKey(c.entity, part)) & r.entityId.equals(c.entityId)))
        .getSingleOrNull();
    if (v != null) {
      if (c.version < v.version) return true;
      if (c.version == v.version && c.deviceId.compareTo(v.deviceId) <= 0) return true;
    }
    final pendingAt = await _pendingAt(c.entity, c.entityId, part);
    return pendingAt != null && pendingAt > c.version;
  }

  Future<int?> _pendingAt(String entity, String id, _Part part) async => (await db
          .customSelect(
              'SELECT MAX(at) AS at FROM sync_outbox WHERE entity = ? AND entity_id = ? AND synced_at IS NULL '
              'AND op IN ${_opsOf(part)}',
              variables: [Variable.withString(entity), Variable.withString(id)])
          .getSingle())
      .readNullable<int>('at');

  Future<bool> _exists(String table, String id) async =>
      (await db.customSelect('SELECT 1 FROM $table WHERE id = ?', variables: [Variable.withString(id)]).get()).isNotEmpty;

  /// The order line exists and belongs to its header's current line set.
  Future<bool> _lineOfWinningRevision(String id) async => (await db.customSelect(
          'SELECT 1 FROM purchase_order_items i JOIN purchase_orders o ON o.id = i.order_id '
          'WHERE i.id = ? AND i.lines_rev IS NOT NULL AND i.lines_rev = o.lines_rev',
          variables: [Variable.withString(id)]).get())
      .isNotEmpty;

  Future<_Conflict> _doubleVoidConflict(String saleId, Map<String, Object?> row, String lostShiftId) async {
    final card = await db.customSelect('SELECT code FROM gift_cards WHERE id = ?',
        variables: [Variable.withString('${row['gift_card_id']}')]).getSingleOrNull();
    final code = card?.read<String>('code') ?? '—';
    final shift = await db.customSelect('SELECT number, device_code FROM shifts WHERE id = ?',
        variables: [Variable.withString(lostShiftId)]).getSingleOrNull();
    return _Conflict(
        SyncConflictKind.doubleVoid,
        'gift_card_sales',
        saleId,
        SyncConflictPayload.doubleVoid(
          giftCode: code,
          number: row['number']! as int,
          code: row['device_code'] as String?,
          amount: row['amount']! as int,
          shiftNumber: shift?.read<int>('number'),
          shiftCode: shift?.readNullable<String>('device_code'),
        ));
  }

  /// Gift cards whose sale was voided (money refunded) while they were spent
  /// on another register: the balance is 0 by definition, so the negative
  /// balance check never sees it (spec §6: surfaced, not prevented). The
  /// amount is the redemption net of returns refunded to the card.
  Future<List<_Conflict>> _voidRedeemConflicts(Map<String, Set<String>> touched) async {
    final t = await SyncAggregates.resolveTargets(db, touched);
    if (t.giftCards.isEmpty) return const [];
    final out = <_Conflict>[];
    final ids = t.giftCards.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, math.min(i + 500, ids.length));
      final rows = await db.customSelect(
          'SELECT g.id, g.code, '
          '(SELECT COALESCE(SUM(p.amount), 0) FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
          "WHERE p.method = 'gift_card' AND (p.gift_card_id = g.id OR (p.gift_card_id IS NULL AND p.reference = g.code)) "
          "AND s.status <> 'voided' AND p.deleted_at IS NULL AND s.deleted_at IS NULL) AS redeemed, "
          // Refunds back to the card (§22 #2(b)): the same subquery as the
          // balance derivation (SyncAggregates.giftCardsSql).
          '(SELECT COALESCE(SUM(r.total), 0) FROM returns r '
          "WHERE r.refund_method = 'gift_card' AND r.deleted_at IS NULL AND r.sale_id IN ("
          'SELECT p.sale_id FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
          "WHERE p.method = 'gift_card' AND (p.gift_card_id = g.id OR (p.gift_card_id IS NULL AND p.reference = g.code)) "
          "AND s.status <> 'voided' AND p.deleted_at IS NULL AND s.deleted_at IS NULL)) AS returned "
          'FROM gift_cards g WHERE g.id IN (${List.filled(part.length, '?').join(', ')}) AND EXISTS '
          "(SELECT 1 FROM gift_card_sales v WHERE v.gift_card_id = g.id AND v.status = 'voided' AND v.deleted_at IS NULL)",
          variables: [for (final id in part) Variable.withString(id)]).get();
      for (final r in rows) {
        // net of the refunds back to the card: a fully returned redemption
        // gave nothing twice
        final redeemed = r.read<int>('redeemed') - r.read<int>('returned');
        if (redeemed <= 0) continue;
        out.add(_Conflict(SyncConflictKind.voidRedeem, 'gift_cards', r.read<String>('id'),
            SyncConflictPayload.voidRedeem(code: r.read<String>('code'), amount: redeemed)));
      }
    }
    return out;
  }

  /// One phone received twice or sold twice on registers that were offline
  /// (its events add up to more than one in stock, or to below zero): both
  /// documents are kept (they happened), the unit's status is derived from
  /// them, and the owner is told (spec §6: surfaced, not prevented).
  Future<List<_Conflict>> _imeiConflicts(Map<String, Set<String>> touched) async {
    if ((touched['imei_events'] ?? const <String>{}).isEmpty) return const [];
    final units = (await SyncAggregates.resolveTargets(db, {'imei_events': touched['imei_events']!})).imeiUnits;
    if (units.isEmpty) return const [];
    return _imeiConflictsOf(units);
  }

  /// [_imeiConflicts] of [units] (null: every unit with events).
  Future<List<_Conflict>> _imeiConflictsOf(Set<String>? units) async {
    final facts = await loadImeiFacts(db, units);
    final out = <_Conflict>[];
    for (final id in units ?? facts.keys.toSet()) {
      final d = deriveImeiState(facts[id] ?? const []);
      if (!d.doubleIn && !d.doubleOut) continue;
      final u = await (db.select(db.imeiUnits)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (u == null) continue;
      final name = await _productName(u.productId);
      out.add(d.doubleOut
          ? _Conflict(SyncConflictKind.imeiDoubleSale, 'imei_units', id,
              SyncConflictPayload.imeiDouble(SyncConflictKind.imeiDoubleSale, imei: u.serialNo, name: name))
          : _Conflict(SyncConflictKind.imeiDoubleReceipt, 'imei_units', id,
              SyncConflictPayload.imeiDouble(SyncConflictKind.imeiDoubleReceipt, imei: u.serialNo, name: name)));
    }
    return out;
  }

  /// A change version (millisecond clock) as a `deleted_at` value (seconds).
  static int _versionSeconds(int version) => version ~/ 1000;

  /// (effect table, `ref_type`) → document table of `ref_id`: pushed before
  /// the effect rows ([_preparePush]).
  static const _docOfEffect = <(String, Object?), String>{
    ('stock_movements', 'receipt'): 'goods_receipts',
    ('stock_movements', 'count'): 'inventory_counts',
    ('supplier_ledger', 'goods_receipt'): 'goods_receipts',
    ('supplier_ledger', 'supplier_payment'): 'supplier_payments',
  };

  /// Rows that point at a row without a foreign key (soft references): a
  /// remote delete keeps such a row, soft-deleted, like for a real FK.
  static const _softReferences = <String, List<({String table, String column})>>{
    'purchase_order_items': [(table: 'goods_receipt_items', column: 'order_item_id')],
  };

  Future<void> _applyDelete(SyncChange c, Map<String, Set<String>> touched, Set<String> written) async {
    final table = c.entity;
    if (!await _exists(table, c.entityId)) return;
    // Resolve cache owners while the row still exists.
    final t = await SyncAggregates.resolveTargets(db, {
      table: [c.entityId]
    });
    void add(String tbl, Set<String> ids) {
      if (ids.isNotEmpty) touched.putIfAbsent(tbl, () => {}).addAll(ids);
    }

    add('products', t.products);
    add('customers', t.customers);
    add('suppliers', t.suppliers);
    add('gift_cards', t.giftCards);
    add('purchase_orders', t.purchaseOrders);
    add('purchase_order_items', t.purchaseOrderItems);
    add('sales', t.sales);
    add('imei_units', t.imeiUnits);
    // A local child still references the row: keep it, soft-deleted.
    final refs = [...?(await _fkMap())[table], ...?_softReferences[table]];
    for (final r in refs) {
      final hit = await db.customSelect('SELECT 1 FROM ${r.table} WHERE "${r.column}" = ? LIMIT 1',
          variables: [Variable.withString(c.entityId)]).get();
      if (hit.isNotEmpty) {
        // Stamped from the change itself (its version is a millisecond
        // clock), not this register's clock: every register that keeps the
        // row stores the same value (the stamp is never pushed).
        await db.customStatement('UPDATE $table SET deleted_at = COALESCE(deleted_at, ?) WHERE id = ?',
            [_versionSeconds(c.version), c.entityId]);
        touched.putIfAbsent(table, () => {}).add(c.entityId);
        return;
      }
    }
    await db.customStatement('DELETE FROM $table WHERE id = ?', [c.entityId]);
    written.add(table);
  }

  /// Draft purchase orders are saved as a whole line set (new line rows,
  /// `lines_rev`). Two registers editing one draft offline would otherwise
  /// end with the union of both line sets under one header: keep only the
  /// lines of the header revision that won LWW (D-025).
  Future<void> _trimDraftOrderLines(Map<String, Set<String>> touched) async {
    final orders = <String>{...?touched['purchase_orders']};
    final items = touched['purchase_order_items']?.toList() ?? const <String>[];
    for (var i = 0; i < items.length; i += 500) {
      final part = items.sublist(i, math.min(i + 500, items.length));
      final rows = await db.customSelect(
          'SELECT DISTINCT order_id FROM purchase_order_items WHERE id IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final id in part) Variable.withString(id)]).get();
      orders.addAll(rows.map((r) => r.read<String>('order_id')));
    }
    for (final o in orders) {
      final h = await db.customSelect('SELECT lines_rev FROM purchase_orders WHERE id = ?',
          variables: [Variable.withString(o)]).getSingleOrNull();
      final rev = h?.readNullable<String>('lines_rev');
      if (rev == null) continue;
      // Lines of a losing revision are only hidden (soft-deleted), never
      // dropped: a later header change can make their revision win again
      // (a draft edit and two offline «send order» crossing), and nobody
      // would ever send them back. The stamp is the line's own creation
      // time, the same on every register (it is not pushed).
      final hidden = await db.customSelect(
          'SELECT id FROM purchase_order_items '
          "WHERE order_id = ? AND ifnull(lines_rev, '') <> ? AND deleted_at IS NULL",
          variables: [Variable.withString(o), Variable.withString(rev)]).get();
      final shown = await db.customSelect(
          'SELECT id FROM purchase_order_items WHERE order_id = ? AND lines_rev = ? AND deleted_at IS NOT NULL',
          variables: [Variable.withString(o), Variable.withString(rev)]).get();
      if (hidden.isEmpty && shown.isEmpty) continue;
      await db.customStatement(
          "UPDATE purchase_order_items SET deleted_at = created_at WHERE order_id = ? AND ifnull(lines_rev, '') <> ? "
          'AND deleted_at IS NULL',
          [o, rev]);
      // Lines of the winning revision hidden by an earlier pull come back.
      await db.customStatement(
          'UPDATE purchase_order_items SET deleted_at = NULL WHERE order_id = ? AND lines_rev = ? AND deleted_at IS NOT NULL',
          [o, rev]);
      touched.putIfAbsent('purchase_order_items', () => {}).addAll([
        for (final r in [...hidden, ...shown]) r.read<String>('id'),
      ]);
    }
  }

  /// Unique keys that collided offline (spec §5): the row with the lower
  /// version loses the value (barcode / card / gift code); for document
  /// numbers the NEWER document gets a suffixed register code, so existing
  /// history keeps its numbers.
  ///
  /// A local row with an unpushed edit counts as newer only when that edit
  /// also wins LWW against [c] (`at > c.version`, the [_localWins] rule).
  /// Registers can still judge one collision differently (the edit that
  /// made the local row newer may be replaced before it is pushed), so the
  /// changed loser is pushed like an edit ([_Owed]): every register ends
  /// with the values of the last resolution, never a local-only clearing.
  ///
  /// Returns the id of the local row that lost (and was changed), if any.
  Future<String?> _resolveUnique(
      SyncChange c, Map<String, Object?> data, List<_Conflict> conflicts, List<_Owed> owed) async {
    final table = c.entity;
    if (_numberedUnique.contains(table)) return _resolveNumber(c, data, conflicts, owed);
    final u = _uniqueColumns[table];
    if (u == null) return null;
    final value = data[u.column];
    if (value == null) return null;
    if (u.partial && data['deleted_at'] != null) return null;
    final nameCol = table == 'gift_cards' ? 'code' : 'name';
    final other = await db.customSelect(
        'SELECT id, $nameCol AS name FROM $table WHERE "${u.column}" = ? AND id <> ?'
        '${u.partial ? ' AND deleted_at IS NULL' : ''} LIMIT 1',
        variables: [Variable(value), Variable.withString(c.entityId)]).getSingleOrNull();
    if (other == null) return null;
    final otherId = other.read<String>('id');
    final otherName = other.readNullable<String>('name') ?? '';
    final incomingLoses = !await _incomingNewer(c, table, otherId);
    final loserId = incomingLoses ? c.entityId : otherId;
    final incomingName = '${data[nameCol] ?? ''}';
    final winnerName = incomingLoses ? otherName : incomingName;
    final loserName = incomingLoses ? incomingName : otherName;
    final code = '$value';
    switch (table) {
      case 'products':
        if (incomingLoses) {
          data['barcode'] = null;
        } else {
          await db.customStatement('UPDATE products SET barcode = NULL WHERE id = ?', [otherId]);
        }
        conflicts.add(_Conflict(SyncConflictKind.uniqueBarcode, table, loserId,
            SyncConflictPayload.uniqueBarcode(code: code, winner: winnerName, loser: loserName)));
      case 'customers':
        if (incomingLoses) {
          data['card_number'] = null;
        } else {
          await db.customStatement('UPDATE customers SET card_number = NULL WHERE id = ?', [otherId]);
        }
        conflicts.add(_Conflict(SyncConflictKind.uniqueCard, table, loserId,
            SyncConflictPayload.uniqueCard(code: code, winner: winnerName, loser: loserName)));
      case 'gift_cards':
        // Redemptions point at the card id (sale_payments.gift_card_id),
        // so renaming the loser does not move its money to the winner.
        final newCode = '$code~${loserId.substring(0, math.min(8, loserId.length))}';
        if (incomingLoses) {
          data['code'] = newCode;
          data['status'] = 'blocked';
        } else {
          await db.customStatement("UPDATE gift_cards SET code = ?, status = 'blocked' WHERE id = ?", [newCode, otherId]);
        }
        conflicts.add(_Conflict(SyncConflictKind.uniqueGiftCode, table, loserId,
            SyncConflictPayload.uniqueGiftCode(code: code, newCode: newCode)));
    }
    owed.add(_Owed(table, loserId, c.version + 1));
    return incomingLoses ? null : otherId;
  }

  /// Whether [c] counts as newer than the local row [otherId] (see
  /// [_resolveUnique]).
  Future<bool> _incomingNewer(SyncChange c, String table, String otherId) async {
    final pendingAt = await _pendingAt(table, otherId, _Part.user);
    if (pendingAt != null && pendingAt > c.version) return false;
    final v = await (db.select(db.syncRowVersions)..where((r) => r.entity.equals(table) & r.entityId.equals(otherId)))
        .getSingleOrNull();
    final ov = v?.version ?? 0;
    final od = v?.deviceId ?? '';
    return c.version > ov || (c.version == ov && c.deviceId.compareTo(od) > 0);
  }

  /// (device_code, number) of numbered documents. Two documents only share
  /// them after a restored backup or a copied database file; the newer one
  /// gets the code `<code>~XXXX` (pushed, see [_resolveUnique]). A renamed
  /// open shift of this register stays its current shift
  /// ([AppDatabase.ownShiftsSettingKey]).
  Future<String?> _resolveNumber(
      SyncChange c, Map<String, Object?> data, List<_Conflict> conflicts, List<_Owed> owed) async {
    final table = c.entity;
    final number = data['number'];
    if (number is! int) return null;
    final code = data['device_code'] as String?;
    final other = await db.customSelect(
        "SELECT id FROM $table WHERE ifnull(device_code, '') = ? AND number = ? AND id <> ? LIMIT 1",
        variables: [
          Variable.withString(code ?? ''),
          Variable.withInt(number),
          Variable.withString(c.entityId),
        ]).getSingleOrNull();
    if (other == null) return null;
    final otherId = other.read<String>('id');
    final incomingNewer = await _incomingNewer(c, table, otherId);
    final loserId = incomingNewer ? c.entityId : otherId;
    final newCode = '${code ?? ''}~${loserId.substring(0, math.min(4, loserId.length)).toUpperCase()}';
    if (incomingNewer) {
      data['device_code'] = newCode;
    } else {
      if (table == 'shifts' && code != null && code == await db.deviceCode()) {
        final open = await db.customSelect("SELECT 1 FROM shifts WHERE id = ? AND status = 'open'",
            variables: [Variable.withString(otherId)]).get();
        if (open.isNotEmpty) {
          final own = {
            ...AppDatabase.parseOwnShifts(await db.getSetting(AppDatabase.ownShiftsSettingKey)),
            otherId,
          };
          await db.setSetting(AppDatabase.ownShiftsSettingKey, own.join(','));
        }
      }
      await db.customStatement('UPDATE $table SET device_code = ? WHERE id = ?', [newCode, otherId]);
    }
    conflicts.add(_Conflict(SyncConflictKind.uniqueNumber, table, loserId,
        SyncConflictPayload.uniqueNumber(number: number, code: code, newCode: newCode)));
    owed.add(_Owed(table, loserId, c.version + 1));
    return incomingNewer ? null : otherId;
  }

  /// A sale voided on one register and returned on another, or returned
  /// beyond what was sold on several registers: both are accepted (spec §6)
  /// but the double refund must reach the owner.
  Future<List<_Conflict>> _returnConflicts(Map<String, Set<String>> touched) async {
    final t = await SyncAggregates.resolveTargets(db, touched);
    if (t.sales.isEmpty) return const [];
    final out = <_Conflict>[];
    final ids = t.sales.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, math.min(i + 500, ids.length));
      final rows = await db.customSelect(
          'SELECT s.id, s.number, s.device_code, s.status, s.total, '
          '(SELECT COALESCE(SUM(r.total), 0) FROM returns r WHERE r.sale_id = s.id AND r.deleted_at IS NULL) AS refunded, '
          'EXISTS (SELECT 1 FROM sale_items si WHERE si.sale_id = s.id AND si.deleted_at IS NULL AND '
          '(SELECT COALESCE(SUM(ri.qty), 0) FROM return_items ri WHERE ri.sale_item_id = si.id '
          'AND ri.deleted_at IS NULL) > si.qty + 0.0000001) AS over '
          'FROM sales s WHERE s.id IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final id in part) Variable.withString(id)]).get();
      for (final r in rows) {
        final number = r.read<int>('number');
        final code = r.readNullable<String>('device_code');
        final refunded = r.read<int>('refunded');
        final total = r.read<int>('total');
        final id = r.read<String>('id');
        if (r.read<String>('status') == 'voided') {
          if (refunded > 0) {
            out.add(_Conflict(SyncConflictKind.voidReturn, 'sales', id,
                SyncConflictPayload.voidReturn(number: number, code: code, refunded: refunded)));
          }
        } else if (r.read<int>('over') == 1 || refunded > total) {
          out.add(_Conflict(SyncConflictKind.overReturn, 'sales', id,
              SyncConflictPayload.overReturn(number: number, code: code, refunded: refunded, total: total)));
        }
      }
    }
    return out;
  }

  /// Business conflicts accepted after a batch (spec §6).
  Future<List<_Conflict>> _negativeConflicts(List<AggregateMismatch> changed) async {
    final out = <_Conflict>[];
    final globalAllow = await db.getSetting('allow_negative_stock') == '1';
    for (final m in changed) {
      final d = m.derived;
      if (d is! num || d >= 0) continue;
      switch ((m.table, m.column)) {
        case ('products', 'stock_qty'):
          if (globalAllow) continue;
          final p = await (db.select(db.products)..where((t) => t.id.equals(m.id))).getSingleOrNull();
          if (p == null || !p.trackStock || p.allowNegativeStock) continue;
          out.add(_Conflict(SyncConflictKind.negativeStock, 'products', m.id,
              SyncConflictPayload.negativeStock(name: p.name, qty: d.toDouble(), unit: p.unit)));
        case ('gift_cards', 'balance'):
          final g = await (db.select(db.giftCards)..where((t) => t.id.equals(m.id))).getSingleOrNull();
          if (g == null) continue;
          out.add(_Conflict(SyncConflictKind.negativeGiftBalance, 'gift_cards', m.id,
              SyncConflictPayload.negativeGiftBalance(code: g.code, balance: d.toInt())));
        case ('customers', 'bonus_balance'):
          final c = await (db.select(db.customers)..where((t) => t.id.equals(m.id))).getSingleOrNull();
          if (c == null) continue;
          out.add(_Conflict(SyncConflictKind.negativeBonus, 'customers', m.id,
              SyncConflictPayload.negativeBonus(name: c.name, balance: d.toInt())));
      }
    }
    return out;
  }

  /// `sync_conflicts` row (language-neutral payload, rendered by
  /// [ConflictText] in the current language) + local notification (kind
  /// `system`; its text is fixed in the UI language of the moment, like every
  /// notification). An unresolved conflict of the same kind for the same row
  /// is not repeated.
  Future<void> _record(_Conflict k) async {
    final dup = await (db.select(db.syncConflicts)
          ..where((c) => c.kind.equals(k.kind) & c.entityId.equals(k.entityId) & c.resolved.equals(false))
          ..limit(1))
        .getSingleOrNull();
    if (dup != null) return;
    final details = k.payload.encode();
    await db.into(db.syncConflicts).insert(SyncConflictsCompanion.insert(
        kind: k.kind, entity: Value(k.entity), entityId: Value(k.entityId), details: Value(details)));
    final l = L.current;
    await db.into(db.notifications).insert(NotificationsCompanion.insert(
          id: newId(),
          kind: 'system',
          title: ConflictText.titleOf(l, k.kind, details),
          body: Value(ConflictText.bodyOf(l, details)),
          refType: const Value('sync_conflict'),
          refId: Value(k.entityId),
        ));
  }

  // ------------------------------------------------------------ clock skew

  /// Above this server − register clock difference a `clock_skew` conflict
  /// is recorded (CANON §22.12) and the sync settings show a warning.
  static const clockSkewLimit = Duration(minutes: 2);

  /// Stores the skew measured by the transport ([ClockSkewSource]) in
  /// `sync_state`; above [clockSkewLimit] writes one `clock_skew` conflict
  /// (and its notification) per local day.
  Future<void> _noteClockSkew() async {
    final t = _transport;
    if (t is! ClockSkewSource) return;
    final k = (t as ClockSkewSource).clockSkew;
    if (k == null) return;
    await _set(SyncKeys.clockSkewMs, '${k.skew.inMilliseconds}');
    await _set(SyncKeys.clockSkewAt, '${k.local.millisecondsSinceEpoch}');
    // R3: the server's time is the new mark (it may go down: a register
    // clock that was wrong ahead stops expiring the subscription early).
    await _set(SyncKeys.timeMark, '${k.local.add(k.skew).millisecondsSinceEpoch}');
    if (k.skew.abs() <= clockSkewLimit) return;
    final d = _clock();
    final day = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final id = 'clock_skew:$day';
    final seen = await (db.select(db.syncConflicts)
          ..where((c) => c.kind.equals(ConflictKinds.clockSkew) & c.entityId.equals(id))
          ..limit(1))
        .getSingleOrNull();
    if (seen != null) return;
    await _record(_Conflict(
      ConflictKinds.clockSkew,
      'sync_state',
      id,
      SyncConflictPayload.clockSkew(
        skewMs: k.skew.inMilliseconds,
        serverAt: k.server.millisecondsSinceEpoch,
        localAt: k.local.millisecondsSinceEpoch,
      ),
    ));
    db.notifyUpdates({const TableUpdate('sync_conflicts'), const TableUpdate('notifications')});
  }

  // ------------------------------------------------------------ scheduler

  void _startScheduler() {
    if (!schedulerEnabled || _disposed || _periodic != null) return;
    _periodic = Timer.periodic(schedule.period, (_) => unawaited(_tick()));
    _updatesSub = db.tableUpdates().listen(_onLocalWrite);
  }

  void _stopScheduler() {
    _periodic?.cancel();
    _periodic = null;
    _debounce?.cancel();
    _debounce = null;
    _updatesSub?.cancel();
    _updatesSub = null;
  }

  /// True while the scheduler timers are active.
  bool get schedulerRunning => _periodic != null;

  void _onLocalWrite(Set<TableUpdate> updates) {
    if (!updates.any(
        (u) => u.table == settingsTable || u.table == productPhotoEntity || syncedTables.contains(u.table))) {
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(schedule.debounce, () => unawaited(_tick(onlyIfPending: true)));
  }

  Future<void> _tick({bool onlyIfPending = false}) async {
    if (_disposed || !_foreground || _running != null || _lock != null) return;
    // Bridge 1.9: the store moved to the new DreamPOS; only «Синхронизировать
    // сейчас» tries again (after the update the error is gone).
    if (_status.migrated) return;
    final next = _nextAttemptAt;
    if (next != null && DateTime.now().isBefore(next)) return;
    try {
      if (!await isConnected()) return;
      if (onlyIfPending && await pendingCount() == 0) {
        await refreshStatus();
        return;
      }
      await syncNow();
    } catch (_) {
      // Status and backoff are already updated by _doSync.
    }
  }

  /// Whether [init] has completed.
  bool get initialized => _initialized;
}
