import 'package:flutter_test/flutter_test.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import '../../support/platform_fixture.dart';

void main() {
  test('rich world seeds every bucket', () async {
    final (w, ids) = await seedPlatformRich();
    final api = platformTestApi(w.emu);
    await api.signIn(email: platformOwnerEmail, password: platformPassword);
    final snap = await api.snapshot();
    final now = DateTime.now();
    expect(snap.row(ids['active']!)!.bucketAt(now), StoreBucket.active);
    expect(snap.row(ids['ending']!)!.endingSoonAt(now), isTrue);
    expect(snap.row(ids['trial']!)!.bucketAt(now), StoreBucket.trial);
    expect(snap.row(ids['grace']!)!.bucketAt(now), StoreBucket.grace);
    expect(snap.row(ids['expired']!)!.bucketAt(now), StoreBucket.expired);
    expect(snap.row(ids['pilot']!)!.bucketAt(now), StoreBucket.pilot);
    expect(snap.row(ids['network']!)!.healthAt(now).reasons, contains(StoreHealthReason.tillsOverLimit));
    expect(snap.row(ids['pendingOld']!)!.healthAt(now).level, StoreHealthLevel.bad);
    expect(snap.rows, hasLength(11));
    expect(snap.payments.length, greaterThan(10));
  });
}
