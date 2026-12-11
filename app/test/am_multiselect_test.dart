import 'package:flutter_test/flutter_test.dart';
import 'package:motive/am_multiselect.dart';
import 'package:motive/core/am_render.dart';

Layer layer(int id, int start, int end) => Layer({
  'path': [id],
  'label': 'l$id',
  'kind': 'shape',
  'hidden': false,
  'start_ms': start,
  'end_ms': end,
  'blending': 'normal',
  'props': <String, dynamic>{},
});

Picked picked(int id, List<double> b, List<double> loc) =>
    (layer: layer(id, 0, 1000), bounds: b, location: loc);

/// Each translate as `id: dx,dy,dz`.
List<String> moves(List<Map<String, Object?>> ops) => [
  for (final o in ops)
    '${(o['path'] as List).single}: '
        '${(o['by'] as List).map((v) => (v as num).toDouble()).join(',')}',
];

void main() {
  final a = picked(1, [0, 0, 10, 10], [5, 5]);
  final b = picked(2, [20, 40, 40, 60], [30, 50]);
  final c = picked(3, [100, 10, 110, 20], [105, 15]);

  test('aligns to the selection, not the screen', () {
    expect(moves(alignOps('left', [a, b])), ['2: -20.0,0.0,0.0']);
    expect(moves(alignOps('bottom', [a, b])), ['1: 0.0,50.0,0.0']);
    // Centers move every layer to the middle of the selection's span: 0..40 -> 20.
    expect(moves(alignOps('hcenter', [a, b])), [
      '1: 15.0,0.0,0.0',
      '2: -10.0,0.0,0.0',
    ]);
    expect(alignOps('left', [a]), isEmpty, reason: 'needs two');
  });

  test("vertical centers follow AM's left-most anchor quirk", () {
    expect(moves(alignOps('vcenter', [b, c, a])), [
      '2: 0.0,-45.0,0.0',
      '3: 0.0,-10.0,0.0',
    ]);
  });

  test('distributes the middle layers between the outer two', () {
    expect(moves(alignOps('hdistribute', [c, a, b])), ['2: 25.0,0.0,0.0']);
    expect(alignOps('hdistribute', [a, b]), isEmpty, reason: 'needs three');
  });

  test('time bar: mode, align, distribute, move and trims', () {
    final x = layer(1, 1000, 2000), y = layer(2, 3000, 5000);
    expect(timeBarMode([x, y], 500, 532), TimeBarMode.beforeAll);
    expect(timeBarMode([x, y], 1500, 1532), TimeBarMode.inside);
    expect(timeBarMode([x, y], 6000, 6032), TimeBarMode.afterAll);

    List<Object?> spans(List<Map<String, Object?>> ops) => [
      for (final o in ops) [o['op'], o['start_ms'] ?? o['ms'], o['end_ms']],
    ];
    expect(spans(timeOps('align_start', [x, y], 0, 0, 0)), [
      ['set_timing', 1000, 3000],
    ]);
    expect(spans(timeOps('align_end', [x, y], 0, 0, 0)), [
      ['set_timing', 4000, 5000],
    ]);
    expect(spans(timeOps('move_left', [x, y], 600, 600, 632)), [
      ['set_timing', 600, 1600],
      ['set_timing', 600, 2600],
    ]);
    expect(spans(timeOps('trim_start', [x, y], 1500, 1500, 1532)), [
      ['trim_start', 1500, null],
    ]);
    expect(spans(timeOps('expand_start', [x, y], 500, 500, 532)), [
      ['drag_trim', 500, null],
      ['drag_trim', 500, null],
    ]);
    final z = layer(3, 2500, 3000);
    expect(spans(timeOps('distribute_time', [y, x, z], 0, 0, 0)), [
      ['set_timing', 2000, 2500],
    ]);
  });
}
