import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'am_ui.dart';

/// `GeometryKt.rot`: [v] turned by [deg] degrees, clockwise on screen.
Offset amRot(Offset v, double deg) {
  final a = deg * 0.01745329252, c = math.cos(a), s = math.sin(a);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

/// [p] through the renderer's `matrix` (a, b, c, d, tx, ty).
Offset amApply(List m, List p) {
  final x = (p[0] as num).toDouble(), y = (p[1] as num).toDouble();
  return Offset(
    (m[0] as num) * x + (m[2] as num) * y + (m[4] as num),
    (m[1] as num) * x + (m[3] as num) * y + (m[5] as num),
  );
}

/// One live shape handle drag (gLa.X): the running values of the shape's params, by param id,
/// and how far the layer has moved so far.
class AmHandleDrag {
  AmHandleDrag({
    required this.index,
    required this.handle,
    required this.param,
    required this.values,
    required this.recenter,
    required this.last,
  });

  final int index;

  /// The handle as the renderer gives it, and its param's catalog entry.
  final Map<String, dynamic> handle, param;

  /// Every point param's value and the dragged param's.
  final Map<String, List<double>> values;

  /// The point params X.j keeps centred on the layer origin (types other than size and
  /// offset); empty when the location or one of them is keyed.
  final Set<String> recenter;

  /// The last touch, in scene pixels.
  Offset last;

  /// The layer's move so far, and the part already sent.
  Offset moved = Offset.zero, sent = Offset.zero;

  /// X.S on MOVE to [to] (scene pixels); [t] is the renderer's handle data, [lock] and
  /// [fromCenter] the top bar's preferences.
  void step(
    Offset to,
    Map<String, dynamic> t, {
    required bool lock,
    required bool fromCenter,
  }) {
    final from = last;
    last = to;
    double n(Object? x) => (x as num).toDouble();
    final rotation = n(t['rotation']);
    final own = t['own_scale'] as List, scale = t['scale'] as List;
    final loc = Offset(
      n((t['location'] as List)[0]),
      n((t['location'] as List)[1]),
    );
    // y.wgr: turned back by the layer's rotation, then times its average scale, as AM does.
    final v = amRot(to - from, -rotation) * ((n(own[0]) + n(own[1])) / 2);
    Offset local(Offset p) =>
        Offset((p.dx - loc.dx) / n(scale[0]), (p.dy - loc.dy) / n(scale[1]));
    final c = local(to), pr = local(from);
    var angle =
        (math.atan2(c.dx, c.dy) - math.atan2(pr.dx, pr.dy)) * 180 / math.pi;
    if (angle > 180) {
      angle -= 360;
    } else if (angle < -180) {
      angle += 360;
    }
    final length = c.distance - pr.distance;
    final inv = handle['invert'] as List;
    final one = Offset(inv[0] == true ? -1 : 1, inv[1] == true ? -1 : 1);
    final kind = handle['type'] as String, id = param['id'] as String;
    final a = (param['attrs'] as Map).cast<String, String>();
    List<double> pair(String? s, double d) {
      final v = (s ?? '').split(',').map(double.tryParse).toList();
      return [v.firstOrNull ?? d, v.length > 1 ? v[1] ?? d : d];
    }

    final cur = values[id];
    if (cur == null) return;
    switch (param['tag']) {
      case 'point':
        final half =
            a['type'] == 'size' &&
            const {'x', 'y', 'xy'}.contains(kind) &&
            !fromCenter;
        final f = half ? 0.5 : 1.0;
        var (nx, ny) = (cur[0], cur[1]);
        switch (kind) {
          case 'x':
            nx += v.dx * f * one.dx;
          case 'y':
            ny += v.dy * f * one.dy;
          case 'xy':
            nx += v.dx * f * one.dx;
            ny += v.dy * f * one.dy;
          // AM throws NotImplementedError; no shape has such a handle.
          default:
            return;
        }
        final lo = pair(a['min'], -9999), hi = pair(a['max'], 9999);
        nx = nx.clamp(lo[0], hi[0]);
        ny = ny.clamp(lo[1], hi[1]);
        if (handle['lock_ratio'] == true && lock) {
          final byX = nx * cur[1] / cur[0], byY = ny * cur[0] / cur[1];
          switch (kind) {
            case 'x':
              ny = byX;
            case 'y':
              nx = byY;
            case 'xy':
              (nx, ny) = ((byY + nx) / 2, (ny + byX) / 2);
          }
        }
        if (!nx.isFinite || !ny.isFinite || (nx == cur[0] && ny == cur[1])) {
          return;
        }
        values[id] = [nx, ny];
        if (half) {
          // The opposite edge stays put.
          moved += Offset((nx - cur[0]) * one.dx, (ny - cur[1]) * one.dy);
        } else if (recenter.isNotEmpty) {
          var sum = Offset.zero;
          for (final p in recenter) {
            sum += Offset(values[p]![0], values[p]![1]);
          }
          final mid = sum / recenter.length.toDouble();
          if (mid != Offset.zero) {
            moved += mid;
            for (final p in recenter) {
              values[p] = [values[p]![0] - mid.dx, values[p]![1] - mid.dy];
            }
          }
        }
      case 'spinner':
        final axisList = handle['axis'] as List;
        final axis = amRot(Offset(n(axisList[0]), n(axisList[1])), rotation);
        final w = Offset(v.dx * one.dx, v.dy * one.dy);
        final next = switch (kind) {
          'x' => cur[0] + w.dx,
          'y' => cur[0] + w.dy,
          'xy' => cur[0] + w.dx + w.dy,
          'axis' => cur[0] + w.dx * axis.dx + w.dy * axis.dy,
          'angle' => cur[0] + angle,
          'radius' => cur[0] + length,
          _ => cur[0],
        };
        final min = double.tryParse(a['min'] ?? '') ?? 0;
        final max = double.tryParse(a['max'] ?? '') ?? 1;
        values[id] = [next.clamp(min, max)];
    }
  }
}

/// SETI.renderSelection in editmode_live_shape: the outline in the single selection style and
/// every handle, the [selected] one larger in the accent color; while [dragging]
/// (editmode_live_shape_handle) only the selected handle, over a halo. [k] is screen pixels per
/// scene pixel.
class AmShapeHandles extends CustomPainter {
  AmShapeHandles(this.data, this.k, {this.selected, this.dragging = false});

  final Map<String, dynamic> data;
  final double k;
  final int? selected;
  final bool dragging;

  // Measured on AM: these sizes come out in dp on screen (the code's optiRate and canvas
  // factors cancel), unlike the motion path points'.
  static const _u = 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    final m = data['matrix'] as List;
    final rotation = (data['rotation'] as num).toDouble();
    Offset at(List p) => amApply(m, p) * k;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (!dragging) {
      final o = data['outline'] as Map<String, dynamic>;
      final knots = (o['knots'] as List).cast<List>();
      // The outline is already in scene pixels.
      Offset at(List p) =>
          Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()) * k;
      final path = Path();
      for (var i = 0; i < knots.length; i++) {
        final kn = knots[i];
        if (i == 0) {
          final p = at(kn[0] as List);
          path.moveTo(p.dx, p.dy);
        }
        final next = i + 1 < knots.length
            ? knots[i + 1]
            : o['closed'] == true
            ? knots[0]
            : null;
        if (next == null) break;
        final to = at(next[0] as List);
        if (kn[2] == null && next[1] == null) {
          path.lineTo(to.dx, to.dy);
        } else {
          final c1 = at((kn[2] ?? kn[0]) as List);
          final c2 = at((next[1] ?? next[0]) as List);
          path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, to.dx, to.dy);
        }
      }
      if (o['closed'] == true) path.close();
      // UIColors: singleSelectionBg black, singleSelectionFg white.
      canvas
        ..drawPath(
          path,
          stroke
            ..color = const Color(0xff000000)
            ..strokeWidth = 2.5 * _u,
        )
        ..drawPath(
          path,
          stroke
            ..color = const Color(0xffffffff)
            ..strokeWidth = 2 * _u,
        );
    }
    final handles = (data['handles'] as List).cast<Map<String, dynamic>>();
    for (final (i, h) in handles.indexed) {
      final on = i == selected;
      if (dragging && !on) continue;
      final p = at(h['pos'] as List);
      final ax = h['axis'] as List;
      final axis = amRot(
        Offset((ax[0] as num).toDouble(), (ax[1] as num).toDouble()),
        rotation,
      );
      final square = h['style'] == 'square';
      void shape(double r, Paint paint) {
        if (!square) return canvas.drawCircle(p, r, paint);
        final a = axis * r, c = Offset(-a.dy, a.dx);
        canvas.drawPath(
          Path()
            ..addPolygon([p - a - c, p - a + c, p + a + c, p + a - c], true),
          paint,
        );
      }

      final fill = Paint()..style = PaintingStyle.fill;
      if (dragging) {
        shape(3 * 5 * _u, fill..color = AmColors.y1.withValues(alpha: 0.25));
      }
      final r = (on ? 6 : 5) * _u;
      shape(r, fill..color = on ? AmColors.y1 : const Color(0xffffffff));
      final black = Paint()
        ..color = const Color(0xff000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 * _u;
      shape(r, black);
      _icon(canvas, h['icon'] as String, p, axis, r, black);
    }
  }

  /// ShapeElementKt.drawHandleIcon, sized by the handle's radius [f].
  void _icon(
    Canvas canvas,
    String icon,
    Offset p,
    Offset axis,
    double f,
    Paint paint,
  ) {
    final a = axis * f, c = Offset(-a.dy, a.dx);
    final thin = paint..strokeWidth = f / 8;
    switch (icon) {
      case 'dot':
        canvas.drawCircle(p, f / 2, Paint()..color = paint.color);
      case 'hollow-dot':
        canvas.drawCircle(p, f / 2, thin);
      case 'grip':
        canvas
          ..drawLine(p - a / 4 - c / 2, p - a / 4 + c / 2, thin)
          ..drawLine(p + a / 4 - c / 2, p + a / 4 + c / 2, thin);
      case 'hollow-arrow':
        canvas
          ..drawLine(p - a / 4 - c / 2, p - a / 2, thin)
          ..drawLine(p - a / 4 + c / 2, p - a / 2, thin)
          ..drawLine(p + a / 4 - c / 2, p + a / 2, thin)
          ..drawLine(p + a / 4 + c / 2, p + a / 2, thin);
      case 'arrow':
        final solid = Paint()..color = paint.color;
        canvas
          ..drawPath(
            Path()..addPolygon([
              p - a / 4 - c / 2,
              p - a / 2,
              p - a / 4 + c / 2,
            ], true),
            solid,
          )
          ..drawPath(
            Path()..addPolygon([
              p + a / 4 - c / 2,
              p + a / 2,
              p + a / 4 + c / 2,
            ], true),
            solid,
          );
    }
  }

  @override
  bool shouldRepaint(AmShapeHandles old) =>
      !identical(old.data, data) ||
      old.k != k ||
      old.selected != selected ||
      old.dragging != dragging;
}
