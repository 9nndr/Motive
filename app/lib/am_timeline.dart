// AM's timeline: TimelineLayoutManager, TimelineBackgroundView and KeyframeView of AM 5.0.273,
// drawn in Flutter. The playhead stays in the middle and the tracks scroll under it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';

const _rowHeight = 28.0;
const _rulerHeight = 42.0;
const _headerWidth = 70.0;
const _basePps = 100.0; // timeline_base_dp_per_sec
const _addRoom = 74.0; // add_button_height: extra room below the last row
const _tickColor = Color(0x26ffffff);

/// `PG.Hf9`: the gradient AM gives a layer's bar, before the per-layer variation.
(Color, Color) _baseColors(Layer l) => switch (l.kind) {
  'shape' when l.live => (const Color(0xff52ccbc), const Color(0xff46a8d6)),
  'shape' => (const Color(0xff48c3f5), const Color(0xff156ae0)),
  'drawing' => (const Color(0xff6f92d5), const Color(0xffa772d4)),
  'group' => (const Color(0xfff16586), const Color(0xfff66a28)),
  'text' => (const Color(0xfffad961), const Color(0xfff89436)),
  'audio' => (const Color(0xff5236d1), const Color(0xffaf62d6)),
  'camera' => (const Color(0xffd13665), const Color(0xffaa214a)),
  _ => (const Color(0xffbdc3ce), const Color(0xffa2aec6)),
};

/// The bar gradient: AM varies it by layer id so neighbouring bars differ.
(Color, Color) barColors(Layer l) {
  final (s, e) = _baseColors(l);
  final a = Color.lerp(s, e, ((191 * l.id) % 7) / 7)!;
  final b = Color.lerp(s, e, ((773 * l.id) % 31) / 31)!;
  return (a, Color.lerp(a, b, 0.5)!);
}

/// `TimeKt.formatFrameNumber`: minutes, seconds and the frame within the second.
String formatTime(int ms, int fphs) {
  final fps = fphs / 100;
  final s = ms ~/ 1000;
  final frame = ((ms % 1000) * fps / 1000).floor();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(s ~/ 60)}:${two(s % 60)}:${two(frame)}';
}

/// AM's rounded keyframe diamond, 49.7 by 75 units (x3/Db.java).
final Path _diamond = () {
  final p = Path()
    ..moveTo(49.5739, 34.7699)
    ..lineTo(27.8609, 1.3649)
    ..cubicTo(26.6779, -0.4551, 24.0129, -0.4551, 22.8299, 1.3649)
    ..lineTo(1.1169, 34.7699)
    ..cubicTo(0.0389, 36.4279, 0.0389, 38.5629, 1.1169, 40.2209)
    ..lineTo(22.8299, 73.6259)
    ..cubicTo(24.0129, 75.4459, 26.6779, 75.4459, 27.8609, 73.6259)
    ..lineTo(49.5739, 40.2209)
    ..cubicTo(50.6509, 38.5629, 50.6509, 36.4279, 49.5739, 34.7699)
    ..close();
  return p.shift(const Offset(-24.85, -37.5));
}();

/// The timeline. [layers] are shown top layer first; with [selected] set only that layer is
/// shown, as AM does while a layer is being edited.
class AmTimeline extends StatefulWidget {
  const AmTimeline({
    super.key,
    required this.layers,
    required this.ms,
    required this.durationMs,
    required this.fphs,
    this.thumbs = const {},
    this.bookmarks = const [],
    this.onToggleBookmark,
    this.onBookmarkMenu,
    required this.selected,
    required this.onSeek,
    required this.onSelect,
    required this.onToggleHidden,
  });

  final List<Layer> layers;
  final int ms, durationMs, fphs;

  /// Header pictures by layer path joined with '/'.
  final Map<String, ui.Image> thumbs;

  /// The scene's bookmark times, ascending, on this timeline's clock.
  final List<int> bookmarks;

  /// AM's playheadTouchZone: a tap adds or removes the bookmark at the playhead, a long press
  /// opens its menu at the given global position.
  final VoidCallback? onToggleBookmark;
  final ValueChanged<Offset>? onBookmarkMenu;
  final Layer? selected;
  final ValueChanged<int> onSeek;
  final ValueChanged<Layer> onSelect;
  final ValueChanged<Layer> onToggleHidden;

  @override
  State<AmTimeline> createState() => _AmTimelineState();
}

class _AmTimelineState extends State<AmTimeline> {
  double _zoom = 1;
  double _scrollY = 0;

  // One gesture: pans lock to the first direction moved, two fingers zoom.
  Axis? _lock;
  double _startZoom = 1;
  Offset _lastFocal = Offset.zero;
  double _scrubMs = 0;

  double get _pps => _basePps * _zoom;

  List<Layer> get _rows =>
      widget.selected != null ? [widget.selected!] : widget.layers;

  int _roundToFrame(double ms) {
    final f = widget.fphs > 0 ? widget.fphs : 3000;
    final frame = (ms * f / 100000).round();
    return (frame * 100000 / f).floor();
  }

  @override
  void didUpdateWidget(AmTimeline old) {
    super.didUpdateWidget(old);
    if (old.selected?.id != widget.selected?.id) _scrollY = 0;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _lock = null;
    _startZoom = _zoom;
    _lastFocal = d.localFocalPoint;
    _scrubMs = widget.ms.toDouble();
  }

  void _onScaleUpdate(ScaleUpdateDetails d, double height) {
    final delta = d.localFocalPoint - _lastFocal;
    _lastFocal = d.localFocalPoint;
    if (d.pointerCount > 1) {
      final zoom = _startZoom * d.scale;
      if (zoom * _basePps >= 1) setState(() => _zoom = zoom);
      return;
    }
    _lock ??= delta.distance < 2
        ? null
        : delta.dx.abs() >= delta.dy.abs()
        ? Axis.horizontal
        : Axis.vertical;
    if (_lock == Axis.horizontal) {
      final end = math.max(0, widget.durationMs - 1).toDouble();
      _scrubMs = (_scrubMs - delta.dx * 1000 / _pps).clamp(0, end);
      widget.onSeek(_roundToFrame(_scrubMs));
    } else if (_lock == Axis.vertical) {
      final max = math.max(
        0.0,
        _rows.length * _rowHeight - (height - _rulerHeight) + _addRoom,
      );
      if (_rows.length * _rowHeight > height - _rulerHeight) {
        setState(() => _scrollY = (_scrollY - delta.dy).clamp(0, max));
      }
    }
  }

  void _onTapUp(TapUpDetails d, double width) {
    final p = d.localPosition;
    if (p.dy < _rulerHeight) return _onRulerTap(p.dx, width);
    final row = ((p.dy + _scrollY - _rulerHeight) / _rowHeight).floor();
    if (row < 0 || row >= _rows.length) return;
    final l = _rows[row];
    final x0 = _x(l.startMs, width), x1 = _x(l.endMs, width);
    if (p.dx >= x0 && p.dx <= x1 && p.dx > _headerWidth - 8) widget.onSelect(l);
  }

  /// EditActivity.m8a: a tap on the ruler goes to the bookmark under it (within 21 dp), else to
  /// the next bookmark on the right half or the previous one on the left half.
  void _onRulerTap(double dx, double width) {
    final marks = widget.bookmarks;
    if (marks.isEmpty) return;
    final at = widget.ms + (dx - width / 2) * 1000 / _pps;
    final near = marks.reduce(
      (a, b) => (a - at).abs() <= (b - at).abs() ? a : b,
    );
    if ((near - at).abs() * _pps / 1000 < 21) return widget.onSeek(near);
    final ms = widget.ms;
    final pick = dx > width / 2
        ? marks
              .where((m) => m > ms)
              .fold<int?>(null, (a, m) => a == null || m < a ? m : a)
        : marks
              .where((m) => m < ms)
              .fold<int?>(null, (a, m) => a == null || m > a ? m : a);
    if (pick != null) widget.onSeek(pick);
  }

  /// `TimeKt.roundToFrame`: the middle of the frame [ms] falls in.
  int _frameMid(int ms) {
    final f = ms * widget.fphs ~/ 100000;
    return (f * 100000 + 50000) ~/ math.max(1, widget.fphs);
  }

  double _x(int ms, double width) => (ms - widget.ms) * _pps / 1000 + width / 2;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final rows = _rows;
      final selected = widget.selected != null;
      final here = _frameMid(widget.ms);
      final onMark = widget.bookmarks.any((m) => _frameMid(m) == here);
      return ClipRect(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: _onScaleStart,
          onScaleUpdate: (d) => _onScaleUpdate(d, h),
          onTapUp: (d) => _onTapUp(d, w),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _BarsPainter(
                    rows: rows,
                    ms: widget.ms,
                    fphs: widget.fphs,
                    pps: _pps,
                    scrollY: _scrollY,
                    selected: selected,
                    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
              for (var i = 0; i < rows.length; i++)
                if (_rowTop(i) > _rulerHeight - _rowHeight &&
                    _rowTop(i) < h) ...[
                  Positioned(
                    left: -8,
                    top: _rowTop(i),
                    width: _headerWidth,
                    height: _rowHeight,
                    child: _Header(
                      layer: rows[i],
                      picture: widget.thumbs[rows[i].path.join('/')],
                      onToggleHidden: () => widget.onToggleHidden(rows[i]),
                    ),
                  ),
                  if (!selected)
                    Positioned(
                      right: 5,
                      top: _rowTop(i),
                      height: _rowHeight,
                      child: const ExcludeSemantics(
                        child: Center(child: AmIcon('ac_trackgrip')),
                      ),
                    ),
                  if (selected) ..._trimGrips(rows[i], w, _rowTop(i)),
                ],
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _RulerPainter(
                      ms: widget.ms,
                      durationMs: widget.durationMs,
                      fphs: widget.fphs,
                      pps: _pps,
                      bookmarks: widget.bookmarks,
                    ),
                  ),
                ),
              ),
              Positioned(
                // ctsBgWidth 70; from ctsTextTopMargin - 1 to the digits' bottom + 5.
                left: w / 2 - 35,
                top: 18,
                width: 70,
                height: 16,
                child: IgnorePointer(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Stretched to the bounds AM gives it; flutter_svg ignores BoxFit.fill.
                      SizedBox.expand(
                        child: FittedBox(
                          fit: BoxFit.fill,
                          child: AmIcon(
                            onMark
                                ? 'ic_current_time_bg_select'
                                : 'ic_current_time_bg',
                            width: 69,
                            height: 18,
                          ),
                        ),
                      ),
                      Text(
                        formatTime(widget.ms, widget.fphs),
                        // AM's currentTimePaint sets no typeface: the system default.
                        style: const TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 14,
                          height: 1,
                          color: AmColors.w1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // playheadTouchZone: 100 x 38 dp, 5 dp from the top.
              if (widget.onToggleBookmark != null)
                Positioned(
                  left: w / 2 - 50,
                  top: 5,
                  width: 100,
                  height: 38,
                  child: Semantics(
                    button: true,
                    label: onMark ? 'Remove bookmark' : 'Add bookmark',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onToggleBookmark,
                      onLongPressStart: widget.onBookmarkMenu == null
                          ? null
                          : (d) => widget.onBookmarkMenu!(d.globalPosition),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  double _rowTop(int row) => row * _rowHeight - _scrollY + _rulerHeight;

  // The trim grips AM shows at the ends of the edited layer's bar, at alpha 0.2.
  List<Widget> _trimGrips(Layer l, double w, double top) => [
    Positioned(
      left: _x(l.startMs, w) - 30,
      top: top + 2.5,
      width: 30,
      height: 23,
      child: const IgnorePointer(
        child: Opacity(
          opacity: 0.2,
          child: AmIcon('ac_trimgrip_left', width: 30, height: 23),
        ),
      ),
    ),
    Positioned(
      left: _x(l.endMs, w),
      top: top + 2.5,
      width: 30,
      height: 23,
      child: const IgnorePointer(
        child: Opacity(
          opacity: 0.2,
          child: AmIcon('ac_trimgrip_right', width: 30, height: 23),
        ),
      ),
    ),
  ];
}

/// The track header: a pill with the visibility eye and the layer's picture, or an icon for
/// layers without pixels.
class _Header extends StatelessWidget {
  const _Header({
    required this.layer,
    required this.picture,
    required this.onToggleHidden,
  });

  final Layer layer;
  final ui.Image? picture;
  final VoidCallback onToggleHidden;

  @override
  Widget build(BuildContext context) {
    final thumb = switch (layer.kind) {
      'audio' => 'ac_ic_track_music',
      'null' => 'ic_null_sm',
      'camera' => 'ic_camera_outline_sm',
      _ => null,
    };
    return Stack(
      children: [
        Positioned.fill(
          top: 1,
          bottom: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xff2c313f),
              border: Border.all(color: const Color(0x1affffff), width: 0.5),
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(13),
              ),
            ),
          ),
        ),
        // trackThumb: 32 dp wide, margins 0.5 dp, padding L4 T2 R8 B2.
        if (thumb != null || picture != null)
          Positioned(
            right: 8,
            top: 2.5,
            bottom: 2.5,
            width: 20,
            child: Opacity(
              opacity: layer.hidden ? 0.6 : 1,
              child: thumb != null
                  ? AmIcon(thumb)
                  : RawImage(image: picture, fit: BoxFit.contain),
            ),
          ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 44,
          child: Tooltip(
            message: layer.hidden ? 'Show' : 'Hide',
            child: InkResponse(
              onTap: onToggleHidden,
              radius: 18,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 5, 9, 5),
                child: Opacity(
                  opacity: layer.hidden ? 0.5 : 0.9,
                  child: AmIcon(
                    layer.hidden ? 'ic_visibility_off' : 'ic_visibility',
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.rows,
    required this.ms,
    required this.fphs,
    required this.pps,
    required this.scrollY,
    required this.selected,
    required this.devicePixelRatio,
  });

  final List<Layer> rows;
  final int ms, fphs;
  final double pps, scrollY, devicePixelRatio;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < rows.length; i++) {
      final top = i * _rowHeight - scrollY + _rulerHeight;
      if (top + _rowHeight < _rulerHeight || top > size.height) continue;
      final l = rows[i];
      double x(int t) => (t - ms) * pps / 1000 + size.width / 2;
      final card = Rect.fromLTRB(
        x(l.startMs),
        top + 2.5,
        x(l.endMs),
        top + _rowHeight - 2.5,
      );
      if (card.right < 0 || card.left > size.width || card.width <= 0) {
        continue;
      }
      final rr = RRect.fromRectAndRadius(card, const Radius.circular(3));
      canvas.drawShadow(Path()..addRRect(rr), Colors.black, 1, false);
      canvas.save();
      canvas.clipRRect(rr);
      final (c0, c1) = barColors(l);
      canvas.drawRect(
        card,
        Paint()..shader = LinearGradient(colors: [c0, c1]).createShader(card),
      );
      _stripes(canvas, l, card);
      _label(canvas, l, card);
      _keyframes(canvas, l, card);
      canvas.restore();
    }
  }

  // White frame stripes at alpha 16, half a frame wide, doubled until 10 device pixels wide.
  void _stripes(Canvas canvas, Layer l, Rect card) {
    final span = l.endMs - l.startMs;
    if (span <= 0 || fphs <= 0) return;
    var period = 100000 / fphs;
    var stripe = period / 2 / span * card.width;
    while (stripe > 0 && stripe < 10 / devicePixelRatio) {
      period *= 2;
      stripe *= 2;
    }
    final paint = Paint()..color = const Color(0x10ffffff);
    for (var t = 0.0; t < span; t += period) {
      final x = card.left + t / span * card.width;
      if (x > card.right) break;
      canvas.drawRect(Rect.fromLTWH(x, card.top, stripe, card.height), paint);
    }
  }

  void _label(Canvas canvas, Layer l, Rect card) {
    final text = l.label.isEmpty ? l.kind : l.label;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          // A painter has no DefaultTextStyle; Roboto is Android's default face.
          fontFamily: 'Roboto',
          fontSize: 11,
          color: l.kind == 'audio' ? AmColors.w1 : const Color(0xff000000),
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(0, card.width - 28));
    tp.paint(
      canvas,
      Offset(card.left + 14, card.center.dy - tp.height / 2 - 0.25),
    );
  }

  void _keyframes(Canvas canvas, Layer l, Rect card) {
    final times = <double>{
      for (final p in l.props.values)
        if (p.keyed) ...p.keys.map((k) => k.t),
    };
    if (times.isEmpty) return;
    final span = math.max(1, l.endMs - l.startMs);
    final now = (ms - l.startMs) / span;
    final frame = fphs > 0 ? 100000 / fphs / span : 0;
    for (final t in times) {
      final here = selected && (t - now).abs() <= frame / 2;
      final k = selected ? (here ? 0.85 : 0.65) : 0.4;
      final scale = card.height * k / 75;
      canvas.save();
      canvas.translate(card.left + card.width * t, card.center.dy);
      canvas.scale(scale);
      if (here) {
        canvas.drawPath(
          _diamond,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4 / scale
            ..color = AmColors.accent,
        );
      }
      canvas.drawPath(
        _diamond,
        Paint()..color = selected ? AmColors.w1 : const Color(0xa0ffffff),
      );
      canvas.drawPath(
        _diamond,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (selected ? 1 : 0.5) / scale
          ..color = selected ? const Color(0xff000000) : AmColors.w1,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.rows != rows ||
      old.ms != ms ||
      old.pps != pps ||
      old.scrollY != scrollY ||
      old.selected != selected;
}

/// The 42 dp ruler band over the tracks, its frame ticks, and the playhead line.
class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.ms,
    required this.durationMs,
    required this.fphs,
    required this.pps,
    required this.bookmarks,
  });

  final int ms, durationMs, fphs;
  final double pps;
  final List<int> bookmarks;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, _rulerHeight),
      Paint()..color = AmColors.a10,
    );
    if (fphs > 0) {
      // Tick every power-of-two frames that keeps ticks at least 4 dp apart.
      final minFrames = (4 * 1000 / pps * fphs / 100000).floor();
      var step = 1;
      while (step < minFrames) {
        step *= 2;
      }
      final firstMs = math.max(0.0, ms - w / 2 * 1000 / pps);
      final lastMs = math.min(durationMs + 1.0, ms + w / 2 * 1000 / pps);
      var f = (firstMs * fphs / 100000).floor() ~/ step * step;
      final paint = Paint()..color = _tickColor;
      // TLM.dO: ticks sit at frame mid-times, measured from the playhead time rounded to a
      // frame, so they do not drift while scrubbing within a frame.
      final rounded = ((ms * fphs / 100000).round() * 100000 / fphs).floor();
      for (; f * 100000 / fphs <= lastMs; f += step) {
        final t = ((f * 100000 + 50000) / fphs).floor();
        final x = (t - rounded) * pps / 1000 + w / 2;
        final h = f * 100 % fphs == 0
            ? 18.0
            : f * 100 % (fphs ~/ 2) == 0
            ? 12.0
            : 5.0;
        canvas.drawRect(Rect.fromLTRB(x - 0.5, 0, x + 0.5, h), paint);
      }
    }
    // TLM.dO's bookmarks: a 1 dp line down the ruler at alpha 150 and a flag at its top, wider
    // on the playhead's frame. Appearance 0 is amTimeBookmark1, the only one AM creates.
    if (fphs > 0) {
      int mid(int t) => ((t * fphs ~/ 100000) * 100000 + 50000) ~/ fphs;
      final rounded = mid(ms);
      for (final b in bookmarks) {
        final x = (mid(b) - rounded) * pps / 1000 + w / 2;
        if (x < -4 || x > w + 4) continue;
        canvas.drawRect(
          Rect.fromLTRB(x - 0.5, 0, x + 0.5, _rulerHeight),
          Paint()..color = const Color(0x96f16586),
        );
        final flag = mid(b) == rounded ? 4.0 : 2.0;
        canvas.drawPath(
          Path()
            ..moveTo(x, 0)
            ..lineTo(x, 5)
            ..lineTo(x - flag, 5)
            ..lineTo(x, 1)
            ..close(),
          Paint()..color = const Color(0xfff16586),
        );
      }
    }
    final line = Paint()..color = AmColors.w1;
    canvas.drawRect(Rect.fromLTRB(w / 2 - 0.75, 0, w / 2 + 0.75, 19), line);
    canvas.drawRect(
      Rect.fromLTRB(w / 2 - 0.75, 35, w / 2 + 0.75, size.height),
      line,
    );
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.ms != ms ||
      old.pps != pps ||
      old.durationMs != durationMs ||
      old.bookmarks != bookmarks;
}
