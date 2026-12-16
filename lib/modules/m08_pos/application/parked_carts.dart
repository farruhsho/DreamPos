// Parked (held) receipts: kept in memory and mirrored to
// `parked_carts.json` next to the database, so that a crash or restart of
// the till never loses a customer's basket and a backup carries them (CANON
// §22 #11, DbLocation). Older versions kept them in shared_preferences; the
// first load moves them to the file.
//
// Web build (docs/WEB.md): no file; the list stays in shared_preferences
// (localStorage of the site) under [ParkedCartsController.prefsKey], so a
// reload keeps it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/db/db_location.dart';

import 'cart_controller.dart';

class ParkedCart {
  const ParkedCart({
    required this.id,
    required this.createdAt,
    required this.cart,
    this.note,
    this.cashierName,
  });

  final String id;
  final DateTime createdAt;
  final CartState cart;
  final String? note;
  final String? cashierName;

  int get grossTotal => cart.grossTotal;

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'note': note,
        'cashierName': cashierName,
        'cart': cart.toJson(),
      };

  static ParkedCart fromJson(Map<String, dynamic> j) => ParkedCart(
        id: j['id'] as String,
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
        note: j['note'] as String?,
        cashierName: j['cashierName'] as String?,
        cart: CartState.fromJson(Map<String, dynamic>.from(j['cart'] as Map)),
      );
}

String encodeParked(List<ParkedCart> list) => jsonEncode([for (final p in list) p.toJson()]);

/// Tolerant decoder: corrupted entries are skipped instead of crashing the till.
List<ParkedCart> decodeParked(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  try {
    final data = jsonDecode(raw);
    if (data is! List) return [];
    final out = <ParkedCart>[];
    for (final e in data) {
      try {
        out.add(ParkedCart.fromJson(Map<String, dynamic>.from(e as Map)));
      } catch (_) {
        // skip broken entry
      }
    }
    return out;
  } catch (_) {
    return [];
  }
}

/// Where the parked receipts file lives (next to the DB). Injected so tests
/// can use a temporary directory; a null path (or one that cannot be found)
/// keeps the list in memory only.
final parkedCartsFileProvider = Provider<Future<String?> Function()>(
    (ref) => () async => DbLocation.parkedFileFor(await DbLocation.dbPath()).path);

/// The web build keeps the list in shared_preferences (overridden in tests).
final parkedCartsInPrefsProvider = Provider<bool>((ref) => kIsWeb);

class ParkedCartsController extends AsyncNotifier<List<ParkedCart>> {
  /// The shared_preferences key of versions before the file (migrated once).
  static const prefsKey = 'pos.parked_carts.v1';

  File? _file;

  /// Writes run one after another (a park right after a take must not let
  /// the older list win).
  Future<void> _writing = Future.value();

  /// The list lives in shared_preferences (web build).
  bool _inPrefs = false;

  @override
  Future<List<ParkedCart>> build() async {
    _inPrefs = ref.watch(parkedCartsInPrefsProvider);
    if (_inPrefs) {
      try {
        final old = (await SharedPreferences.getInstance()).getString(prefsKey);
        return old == null ? [] : decodeParked(old);
      } catch (e) {
        debugPrint('Parked receipts: browser storage not readable ($e)');
        return [];
      }
    }
    String? path;
    try {
      path = await ref.watch(parkedCartsFileProvider)();
    } catch (e) {
      debugPrint('Parked receipts: no file location ($e), kept in memory');
    }
    if (path == null) return [];
    final file = _file = File(path);
    if (await file.exists()) {
      try {
        return decodeParked(await file.readAsString());
      } catch (e) {
        debugPrint('Parked receipts: file not readable ($e)');
        return [];
      }
    }
    // One-time move from shared_preferences (versions before the file).
    // Those versions had one store only: its list belongs to the default
    // store profile, never to another store opened on this device.
    if (!DbLocation.isDefaultProfile) return [];
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString(prefsKey);
    if (old == null) return [];
    final list = decodeParked(old);
    await _write(file, encodeParked(list));
    await prefs.remove(prefsKey);
    return list;
  }

  /// Atomic write: a temporary file renamed over the list.
  static Future<void> _write(File file, String data) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(file.path);
  }

  /// The list goes on screen at once; when it cannot be written, the list
  /// shown goes back to what it was and the error goes to the caller (a
  /// receipt is never shown as parked when it is not).
  Future<void> _save(List<ParkedCart> list) async {
    final before = state;
    state = AsyncData(list);
    try {
      await _persist(list);
    } catch (_) {
      state = before;
      rethrow;
    }
  }

  Future<void> _persist(List<ParkedCart> list) async {
    if (_inPrefs) {
      final data = encodeParked(list);
      final Future<void> done = _writing.then((_) async {
        final prefs = await SharedPreferences.getInstance();
        list.isEmpty ? await prefs.remove(prefsKey) : await prefs.setString(prefsKey, data);
      });
      _writing = done.catchError((Object e) => debugPrint('Parked receipts: not saved ($e)'));
      await done;
      return;
    }
    final file = _file;
    if (file == null) return;
    final data = encodeParked(list);
    final done = _writing.then((_) => _write(file, data));
    _writing = done.catchError((Object e) => debugPrint('Parked receipts: not saved ($e)'));
    await done;
  }

  Future<List<ParkedCart>> _current() async => state.value ?? await future;

  Future<ParkedCart> park(CartState cart, {String? note, String? cashierName}) async {
    final p = ParkedCart(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      // approval grants stay with the till's memory, never with a parked
      // cart (§22 #1): its discount is confirmed again at checkout
      cart: cart.copyWith(selectedKey: null, grantIds: const []),
      note: (note ?? '').trim().isEmpty ? null : note!.trim(),
      cashierName: cashierName,
    );
    await _save([...await _current(), p]);
    return p;
  }

  /// Removes and returns the parked cart (null if it is already gone —
  /// e.g. restored on another window).
  Future<ParkedCart?> take(String id) async {
    final list = await _current();
    ParkedCart? found;
    for (final p in list) {
      if (p.id == id) found = p;
    }
    if (found == null) return null;
    await _save([for (final p in list) if (p.id != id) p]);
    return found;
  }

  Future<void> remove(String id) async => take(id);

  /// Puts [p] back in the list on screen without writing (it could not be
  /// written): a receipt taken out is never lost while the till runs; the
  /// next successful write stores it with the rest.
  Future<void> keepShown(ParkedCart p) async {
    final list = await _current();
    if (list.any((x) => x.id == p.id)) return;
    state = AsyncData([...list, p]);
  }
}

final parkedCartsProvider =
    AsyncNotifierProvider<ParkedCartsController, List<ParkedCart>>(ParkedCartsController.new);
