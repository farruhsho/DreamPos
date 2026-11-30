// Registrations of the posting kernel (MM §8.3): guards, journal writers,
// the transaction runner and the event bus of one database. The kernel never
// imports modules; the composition root (lib/app/posting_setup.dart) builds
// the registry from module implementations, and tests get the same wiring
// through test/flutter_test_config.dart.
import '../../core/db/database.dart';
import 'document_poster.dart';
import 'drawer_port.dart';
import 'effects.dart';
import 'event_outbox.dart';
import 'flags.dart';
import 'posting_guard.dart';
import 'posting_scope.dart';

/// Writer of one journal, implemented by its owner module (MM §5.1 step 4:
/// the writer computes the row id, inserts the row, refuses an existing id
/// with `effect_done`, and updates its caches in the same transaction).
abstract interface class EffectWriter {
  EffectJournal get journal;
  Future<void> apply(Effect effect, PostingRun run);
}

/// Journals whose tables exist only from schema v8.
const Set<EffectJournal> v8OnlyJournals = {EffectJournal.money, EffectJournal.employee, EffectJournal.gl};

final class PostingRegistry {
  PostingRegistry({
    required this.guards,
    this.transaction,
    EventBus? bus,
    Iterable<EffectWriter> writers = const [],
    this.postingEk = kPostingEk,
    DrawerCashPort? drawer,
  })  : _drawer = drawer,
        bus = bus ?? EventBus() {
    writers.forEach(register);
  }

  final GuardChain guards;

  /// Null: `db.transaction`.
  final TransactionRunner? transaction;
  final EventBus bus;

  /// Whether v8 writers may be registered (build.posting_ek).
  final bool postingEk;

  final DrawerCashPort? _drawer;

  /// The cash drawer of shifts (M14), for posters of M08/M09 that pay cash
  /// out (returns, voids); fails closed when nothing is installed.
  DrawerCashPort get drawer => _drawer ?? (throw StateError('no DrawerCashPort registered'));

  final Map<EffectJournal, EffectWriter> _writers = {};

  /// Registers the writer of its journal (one per journal). Writers of v8
  /// journals need build.posting_ek.
  void register(EffectWriter w) {
    if (v8OnlyJournals.contains(w.journal) && !postingEk) {
      throw StateError('${w.journal.name} writer needs build.posting_ek (schema v8)');
    }
    if (_writers.containsKey(w.journal)) throw StateError('${w.journal.name} writer registered twice');
    _writers[w.journal] = w;
  }

  /// The writer of [j]; fails closed when nothing is registered.
  EffectWriter writerFor(EffectJournal j) =>
      _writers[j] ?? (throw StateError('no ${j.name} effect writer registered'));

  bool hasWriter(EffectJournal j) => _writers.containsKey(j);

  final Map<String, DocumentPoster<Object?, Object?, Object?>> _posters = {};

  /// Registers [poster] under [name] for a module that posts a document type
  /// owned by a module it may not import (e.g. M08 `SaleService.returnItems`
  /// posts the M09 return: MM §8.2 lets M09 call M08, not the other way).
  void registerPoster(String name, DocumentPoster<Object?, Object?, Object?> poster) {
    if (_posters.containsKey(name)) throw StateError('poster $name registered twice');
    _posters[name] = poster;
  }

  /// The poster registered under [name]; fails closed when nothing (or a
  /// poster of other command/result types) is registered.
  DocumentPoster<C, Object?, R> posterOf<C, R>(String name) {
    final p = _posters[name];
    if (p is DocumentPoster<C, Object?, R>) return p;
    throw StateError(p == null ? 'no poster $name registered' : 'poster $name has other types: $p');
  }

  /// Builds the registry of a database (set by the composition root and by
  /// test/flutter_test_config.dart).
  static PostingRegistry Function(AppDatabase db)? defaultFactory;

  static final Expando<PostingRegistry> _byDb = Expando('PostingRegistry');

  /// The registry of [db]. Without [defaultFactory] and without [install]
  /// the posting kernel refuses to run (fail-closed).
  static PostingRegistry of(AppDatabase db) {
    final r = _byDb[db];
    if (r != null) return r;
    final f = defaultFactory;
    if (f == null) throw StateError('posting not registered: set PostingRegistry.defaultFactory');
    return _byDb[db] = f(db);
  }

  /// Forgets the registry of [db]; the next [of] builds it again (M03
  /// `PermissionGuard.install` replaces the guard the registry holds).
  static void reset(AppDatabase db) => _byDb[db] = null;

  /// Tests: use [registry] for [db].
  static PostingRegistry install(AppDatabase db, PostingRegistry registry) => _byDb[db] = registry;
}
