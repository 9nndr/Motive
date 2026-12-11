import 'package:flutter_test/flutter_test.dart';
import 'package:motive/am_shape_handles.dart';

void main() {
  // A layer at (100, 50), not turned or scaled.
  final t = {
    'matrix': [1, 0, 0, 1, 100, 50],
    'location': [100, 50],
    'scale': [1, 1],
    'rotation': 0,
    'own_scale': [1, 1],
  };
  Map<String, dynamic> size(
    String type, {
    bool lock = false,
    List invert = const [false, false],
  }) => {
    'type': type,
    'invert': invert,
    'lock_ratio': lock,
    'axis': [1, 0],
  };
  final sizeParam = {
    'id': 'size',
    'tag': 'point',
    'attrs': {'type': 'size'},
  };

  AmHandleDrag drag(
    Map<String, dynamic> handle,
    Map<String, dynamic> param,
    Map<String, List<double>> values, {
    Set<String> recenter = const {},
  }) => AmHandleDrag(
    index: 0,
    handle: handle,
    param: param,
    values: values,
    recenter: recenter,
    last: const Offset(200, 50),
  );

  test('an edge handle sizes from the center or from the far edge', () {
    final d = drag(size('x'), sizeParam, {
      'size': [100, 100],
    });
    d.step(const Offset(210, 50), t, lock: false, fromCenter: true);
    expect(d.values['size'], [110, 100]);
    expect(d.moved, Offset.zero);
    // From the edge: half the move, and the layer follows so the far edge stays.
    final e = drag(size('x', invert: [true, false]), sizeParam, {
      'size': [100, 100],
    });
    e.step(const Offset(190, 50), t, lock: false, fromCenter: false);
    expect(e.values['size'], [105, 100]);
    expect(e.moved, const Offset(-5, 0));
  });

  test('a lock-ratio corner keeps the ratio', () {
    final d = drag(size('xy', lock: true), sizeParam, {
      'size': [100, 50],
    });
    d.step(const Offset(220, 50), t, lock: true, fromCenter: true);
    // x gives 120 (y 60), y stays 50 (x 100): the two are averaged.
    expect(d.values['size'], [110, 55]);
  });

  test('a line point is kept centred on the layer', () {
    final p = {
      'id': 'p2',
      'tag': 'point',
      'attrs': {'type': 'layer'},
    };
    final d = drag(
      size('xy'),
      p,
      {
        'p1': [-100, 100],
        'p2': [100, -100],
      },
      recenter: {'p1', 'p2'},
    );
    d.step(const Offset(220, 70), t, lock: false, fromCenter: true);
    // p2 moved by (20, 20); the centre (10, 10) went to the layer.
    expect(d.values['p1'], [-110, 90]);
    expect(d.values['p2'], [110, -90]);
    expect(d.moved, const Offset(10, 10));
  });

  test('spinner handles follow their axis, angle and radius', () {
    final r = {
      'id': 'radius',
      'tag': 'spinner',
      'attrs': {'min': '0', 'max': '2000'},
    };
    final d = drag(
      {
        'type': 'radius',
        'invert': [false, false],
        'axis': [1, 0],
      },
      r,
      {
        'radius': [100],
      },
    );
    d.step(const Offset(230, 50), t, lock: false, fromCenter: true);
    expect(d.values['radius']![0], closeTo(130, 1e-9));
    final a = {
      'id': 'a',
      'tag': 'spinner',
      'attrs': {'min': '-3600', 'max': '3600'},
    };
    final e = AmHandleDrag(
      index: 0,
      handle: {
        'type': 'angle',
        'invert': [false, false],
        'axis': [0, -1],
      },
      param: a,
      values: {
        'a': [0],
      },
      recenter: const {},
      last: const Offset(200, 50),
    );
    e.step(const Offset(100, -50), t, lock: false, fromCenter: true);
    // atan2(x, y) from (100, 0) to (0, -100): 180 - 90 = 90º.
    expect(e.values['a']![0], closeTo(90, 1e-9));
    final c = drag(
      {
        'type': 'x',
        'invert': [false, false],
        'axis': [1, 0],
      },
      {
        'id': 'c',
        'tag': 'spinner',
        'attrs': {'min': '0', 'max': '20'},
      },
      {
        'c': [15],
      },
    );
    c.step(const Offset(220, 50), t, lock: false, fromCenter: true);
    expect(c.values['c'], [20]);
  });
}
