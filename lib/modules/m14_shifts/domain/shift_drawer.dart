// M14 implementation of the posting kernel's DrawerCashPort (installed by
// lib/app/posting_setup.dart): the shift row, «this register» by the same
// rule as ShiftService.currentShift, and the expected cash of the shift
// report (D-010).
import '../../../core/db/database.dart';
import '../../../domain/posting/drawer_port.dart';
import 'shift_service.dart';

final class ShiftDrawerCash implements DrawerCashPort {
  const ShiftDrawerCash(this.db);
  final AppDatabase db;

  @override
  Future<Shift?> shiftById(String id) => (db.select(db.shifts)..where((s) => s.id.equals(id))).getSingleOrNull();

  @override
  Future<bool> isOwnShift(Shift shift) async {
    final code = await db.deviceCode();
    // A shift without a code was opened here before sync was set up: synced
    // shifts of other registers always carry their register's code.
    if (code == null || shift.deviceCode == null || shift.deviceCode == code) return true;
    final own = AppDatabase.parseOwnShifts(await db.getSetting(AppDatabase.ownShiftsSettingKey));
    return own.contains(shift.id);
  }

  @override
  Future<int> expectedCash(String shiftId) async => (await ShiftService(db).report(shiftId)).expectedCash;
}
