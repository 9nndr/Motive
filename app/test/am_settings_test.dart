import 'package:flutter_test/flutter_test.dart';
import 'package:motive/am_settings.dart';

void main() {
  test('shape values read as AM writes them (swm.BTh)', () {
    expect(amParamText(100, 1), '100');
    expect(amParamText(2.5, 0.01), '2.50');
    expect(amParamText(0, 0.1), '0.0');
    expect(amParamText(45, 1, angle: true), '45º');
    expect(amParamText(360, 1, angle: true), '360º');
    expect(amParamText(450, 1, angle: true), '90º');
    expect(amParamText(-450, 1, angle: true), '-90º');
    expect(amTurnsText(360), isNull);
    expect(amTurnsText(450), '1× + ');
    expect(amTurnsText(-450), '-1×');
    expect(amTurnsText(-720), '-2×');
  });
}
