// The phone-browser camera capture (lib/core/hardware/web/web_camera_web.dart)
// ends as cancelled only after the page has stayed in front for the grace
// time with no photo (review 2026-12-06): Chrome's first-use camera
// permission prompt gives the page the focus back before the camera opens,
// and the shot framed after that must not be dropped.
import 'package:dreampos/core/hardware/web/web_camera_grace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the wait stops while the page is away and restarts when it is back', (tester) async {
    var expired = 0;
    final grace = CameraReturnGrace(const Duration(seconds: 5), () => expired++);

    // permission prompt closed: the page is back, then the camera opens
    grace.back();
    await tester.pump(const Duration(seconds: 2));
    grace.away();
    // the user frames the shot for a while
    await tester.pump(const Duration(seconds: 30));
    expect(expired, 0, reason: 'never cancelled while the camera is in front');
    expect(grace.waiting, isFalse);

    // back from the camera with no photo: cancelled after the grace time
    grace.back();
    await tester.pump(const Duration(seconds: 4));
    expect(expired, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(expired, 1);

    // the capture ended: nothing runs later
    grace
      ..back()
      ..cancel();
    await tester.pump(const Duration(seconds: 10));
    expect(expired, 1);
  });
}
