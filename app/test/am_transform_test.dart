import 'package:flutter_test/flutter_test.dart';
import 'package:motive/am_transform.dart';

void main() {
  test('the trackpad sticks for 25 units at a snap, then moves one for one', () {
    final m = AmSnapMap([const AmSnap(false, 100, AmGuide(false, 300))]);
    expect(m.snapped(50), closeTo(50, 1e-6));
    expect(m.snapped(110), 100);
    expect(m.snapped(130), closeTo(105, 1e-6));
    expect(m.guidesAt(100), [const AmGuide(false, 300)]);
    // A snap where the touch began holds from -12.5 to 12.5.
    final z = AmSnapMap([const AmSnap(false, 0, AmGuide(false, 0))]);
    expect(z.snapped(10), 0);
    expect(z.snapped(-10), 0);
    expect(z.snapped(20), closeTo(7.5, 1e-6));
  });

  test('the dial sticks within 2° of each 45° and stretches the rest', () {
    expect(amSnap45(1.9), 0);
    expect(amSnap45(10), closeTo(8 / 41 * 45, 1e-9));
    expect(amSnap45(44), 45);
    expect(amSnap45(100), closeTo(8 / 41 * 45 + 90, 1e-9));
    expect(amSnap45(359), 360);
  });
}
