import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motive/am_timeline.dart';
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

void main() {
  // 400 px wide: the playhead (0 ms) sits at x 200; 100 px is one second.
  Future<List<Object>> drag(
    WidgetTester t, {
    required List<Layer> layers,
    Layer? selected,
    required Offset from,
    required Offset by,
    Duration hold = const Duration(milliseconds: 450),
    Set<int> multi = const {},
  }) async {
    final got = <Object>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 280,
              child: AmTimeline(
                layers: layers,
                ms: 0,
                durationMs: 5000,
                fphs: 3000,
                thumbs: const {},
                bookmarks: const [],
                selected: selected,
                onSeek: (_) {},
                onSelect: (l) => got.add('select ${l.label}'),
                onToggleHidden: (_) {},
                onRetime: (l, edit, s, e) => got.add('${edit.name} $s..$e'),
                onReorder: (l, row) => got.add('reorder ${l.label} $row'),
                multi: multi,
                onMulti: (set) =>
                    got.add('multi ${(set.toList()..sort()).join(',')}'),
                onMoveMany: (spans) => got.add(
                  'many ${[for (final (l, s, e) in spans) '${l.label} $s..$e'].join(', ')}',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final origin = t.getTopLeft(find.byType(AmTimeline));
    final g = await t.startGesture(origin + from);
    await t.pump(hold);
    await g.moveBy(by);
    await t.pump();
    await g.up();
    await t.pump();
    return got;
  }

  final a = layer(1, 1000, 1500); // x 300..350
  const row0 = 42 + 14.0;

  testWidgets('the end grip lengthens the selected layer to a frame start', (
    t,
  ) async {
    // The end grip sits in the 30 px right of the bar's end (x 350).
    final got = await drag(
      t,
      layers: [a],
      selected: a,
      from: const Offset(365, row0),
      by: const Offset(21, 0),
    );
    // 1500 + 210 ms, cut to the start of frame 51 at 30 fps.
    expect(got, ['trimEnd 1000..1700']);
  });

  testWidgets('the start grip trims, never past one frame from the end', (
    t,
  ) async {
    final got = await drag(
      t,
      layers: [a],
      selected: a,
      from: const Offset(285, row0),
      by: const Offset(90, 0),
    );
    // AM's floor: the end minus one frame (33 ms) plus 1.
    expect(got, ['trimStart 1468..1500']);
  });

  testWidgets('holding a bar moves it, keeping its length', (t) async {
    final got = await drag(
      t,
      layers: [a],
      from: const Offset(320, row0),
      by: const Offset(-50, 0),
    );
    expect(got, ['move 500..1000']);
  });

  testWidgets('moving before the hold is a scroll, not a move', (t) async {
    final got = await drag(
      t,
      layers: [a],
      from: const Offset(320, row0),
      by: const Offset(-50, 0),
      hold: const Duration(milliseconds: 100),
    );
    expect(got, isEmpty);
  });

  testWidgets('a long press beside the bars reorders the rows', (t) async {
    final b = layer(2, 0, 500);
    final got = await drag(
      t,
      layers: [a, b],
      from: const Offset(360, row0 + 28),
      by: const Offset(0, -28),
    );
    expect(got, ['reorder l2 0']);
  });

  testWidgets('the grip column reorders even over a bar', (t) async {
    final long = layer(3, 0, 9000); // runs under the grip column
    final got = await drag(
      t,
      layers: [layer(1, 0, 9000), long],
      from: const Offset(392, row0 + 28),
      by: const Offset(0, -28),
    );
    expect(got, ['reorder l3 0']);
  });

  testWidgets('a held header starts multi-select', (t) async {
    final got = await drag(
      t,
      layers: [a, layer(2, 0, 500)],
      from: const Offset(50, row0),
      by: Offset.zero,
    );
    expect(got, ['multi 1']);
  });

  testWidgets('dragging on from a held header adds the headers it passes', (
    t,
  ) async {
    final got = await drag(
      t,
      layers: [a, layer(2, 0, 500)],
      from: const Offset(50, row0),
      by: const Offset(0, 28),
    );
    // The timeline is told each set; the test keeps passing the old one.
    expect(got, ['multi 1', 'multi 2']);
  });

  testWidgets('a header tap toggles while multi-select is on', (t) async {
    final got = await drag(
      t,
      layers: [a, layer(2, 0, 500)],
      multi: {1},
      from: const Offset(50, row0 + 28),
      by: Offset.zero,
      hold: const Duration(milliseconds: 50),
    );
    expect(got, ['multi 1,2']);
  });

  testWidgets('holding a picked bar moves every picked layer', (t) async {
    final got = await drag(
      t,
      layers: [a, layer(2, 0, 500)],
      multi: {1, 2},
      from: const Offset(320, row0),
      by: const Offset(50, 0),
    );
    expect(got, ['many l1 1500..2000, l2 500..1000']);
  });
}
