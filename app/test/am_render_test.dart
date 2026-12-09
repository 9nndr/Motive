// Calls the real renderer through FFI. Needs `cargo build --release` in render/ and AM's
// extracted assets in re/ (git-ignored); skipped without them.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:motive/core/am_render.dart';

void main() {
  const assets = '../re/extracted/assets';
  final skip = Directory(assets).existsSync() ? false : 'no $assets';

  test('opens a project and renders a frame through FFI', () async {
    final xml = Uint8List.fromList(
      '<scene width="4" height="2" fps="30" bgcolor="#ff0000ff">'
              '<shape id="1" startTime="0" endTime="500" fillType="color" s=".rect">'
              '<transform><location value="1.0,1.0,0.0" /></transform>'
              '<fillColor value="#ffff0000" />'
              '<property name="size" type="vec2" value="1.0,1.0" /></shape>'
              '</scene>'
          .codeUnits,
    );
    final v = await Viewer.open(xml, assets);
    expect([v.width, v.height, v.durationMs, v.fphs], [4, 2, 500, 3000]);
    final f = await v.render(100);
    expect(f.rgba.sublist(0, 4), [255, 0, 0, 255]);
    expect(f.rgba.sublist(12, 16), [0, 0, 255, 255]);
    expect(f.skipped, isEmpty);
    v.close();
    expect(
      () => Viewer.open(Uint8List.fromList('<a>'.codeUnits), assets),
      throwsA(isA<RenderFailure>()),
    );
  }, skip: skip);
}
