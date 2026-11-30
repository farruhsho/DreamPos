// The cash drawer of a shift as the posters of returns and voids see it
// (CANON §22 #2(г), ROADMAP §7.1 row 2, CSI POS-48): money going out of the
// till needs an open shift of this register and the cash to be in the
// drawer (D-010 expected cash). M14 owns shifts and their report; M08/M09
// may not import M14 (MM §8.2), so they reach it through this port, which
// lib/app/posting_setup.dart installs into the posting registry.
import '../../core/db/database.dart';

abstract interface class DrawerCashPort {
  /// The shift [id], or null when there is none.
  Future<Shift?> shiftById(String id);

  /// Whether [shift] belongs to this register (its device code, or one this
  /// database kept as its own, D-025): other registers' shifts are synced
  /// here too.
  Future<bool> isOwnShift(Shift shift);

  /// Cash expected in the drawer of [shiftId] now (D-010, the shift report).
  Future<int> expectedCash(String shiftId);
}
