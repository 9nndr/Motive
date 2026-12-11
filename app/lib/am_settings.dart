import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'am_ui.dart';

/// AM's colors that only the settings rows use.
const amS10 = Color(0xff262a3c);
const amP3 = Color(0xffa9abb4);
const amP6 = Color(0xff9d9fa5);
const amP10 = Color(0xff474d70);
const amP11 = Color(0xff3d4260);
const amC1 = Color(0xff69fc97);
const _d1 = Color(0xffbdbdbd);

/// AM's ValueSpinner (com.alightcreative.widget.ValueSpinner): a ruler of ticks, one value per
/// tick (5.5 dp, whole pixels), fading to both edges, every fifth tick white, and the needle on
/// the current value. Dragging left raises the value; a fling over 300 px/s coasts, then snaps.
class AmValueSpinner extends StatefulWidget {
  const AmValueSpinner({
    super.key,
    required this.value,
    required this.onChanged,
    this.min,
    this.max,
    this.onStart,
    this.onEnd,
    this.needle = AmColors.y1,
    this.zeroLine = false,
    this.tickSpacing = 5.5,
    this.inset = 8,
    this.snapped = false,
    this.bright = const {},
  });

  final int value;

  /// brightMarks: values drawn like the zero line, as a param's ticks are.
  final Set<int> bright;

  /// tickSpacing in dp, truncated to whole pixels, and paddingTop/Bottom: where the ticks end.
  final double tickSpacing, inset;

  /// The range, when AM sets limitRange; null leaves that side open.
  final int? min, max;
  final ValueChanged<int> onChanged;
  final VoidCallback? onStart, onEnd;
  final Color needle;
  final bool zeroLine;

  /// VS: pendingSnap starts true, so the first draw moves the needle onto the middle tick;
  /// each setValue moves it back half a tick. Panels that set no value after the first draw,
  /// as Move & Transform's, show it snapped.
  final bool snapped;

  @override
  State<AmValueSpinner> createState() => _AmValueSpinnerState();
}

class _AmValueSpinnerState extends State<AmValueSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fling;
  double? _scroll; // In logical px, value * spacing at rest.
  bool _tracking = false;
  int _last = 0;

  @override
  void initState() {
    super.initState();
    _fling = AnimationController.unbounded(vsync: this)
      ..addListener(() => _scrollTo(_fling.value));
  }

  double _spacing(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (widget.tickSpacing * dpr).floorToDouble() / dpr;
  }

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  double _clamp(double s, double ts) => s.clamp(
    widget.min == null ? double.negativeInfinity : widget.min! * ts,
    widget.max == null ? double.infinity : widget.max! * ts,
  );

  void _scrollTo(double s) {
    final ts = _spacing(context);
    final c = _clamp(s, ts);
    setState(() => _scroll = c);
    final v = (c / ts).round();
    if (v != _last) {
      _last = v;
      widget.onChanged(v);
    }
    // limitRange: reaching an end stops a fling.
    if (_fling.isAnimating && c != s) _fling.stop();
  }

  void _start() {
    if (_tracking) return;
    _tracking = true;
    widget.onStart?.call();
  }

  void _stop() {
    final ts = _spacing(context);
    final snapped = ((_scroll ?? 0) / ts).round() * ts;
    _tracking = false;
    widget.onEnd?.call();
    setState(() => _scroll = snapped);
  }

  @override
  Widget build(BuildContext context) {
    final ts = _spacing(context);
    if (!_tracking) {
      _scroll = widget.value * ts;
      _last = widget.value;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragDown: (_) => _fling.stop(),
      onHorizontalDragUpdate: (d) {
        _start();
        _scrollTo(_scroll! - d.delta.dx);
      },
      onHorizontalDragEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        if (vx.abs() * dpr <= 300) return _stop();
        // shortcut: Flutter's Android-style scroll physics stand in for OverScroller's fling
        // curve; the snap and the stop at the range ends are AM's.
        _fling.value = _scroll!;
        _fling
            .animateWith(
              ClampingScrollSimulation(position: _scroll!, velocity: -vx),
            )
            .whenCompleteOrCancel(() {
              if (mounted && _tracking) _stop();
            });
      },
      onHorizontalDragCancel: () {
        if (_tracking) _stop();
      },
      child: CustomPaint(
        size: Size.infinite,
        painter: _SpinnerPainter(
          scroll: _scroll!,
          spacing: ts,
          min: widget.min,
          max: widget.max,
          needle: widget.needle,
          zeroLine: widget.zeroLine,
          bright: widget.bright,
          inset: widget.inset,
          snapped: widget.snapped,
          px: 1 / dpr,
        ),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({
    required this.scroll,
    required this.spacing,
    required this.min,
    required this.max,
    required this.needle,
    required this.zeroLine,
    required this.bright,
    required this.inset,
    required this.snapped,
    required this.px,
  });

  /// One device pixel: AM reads tickWidth and needleWidth with getDimensionPixelOffset, so
  /// 0.5 dp and 1.5 dp are truncated to whole pixels.
  final double scroll, spacing, px, inset;
  final int? min, max;
  final Color needle;
  final bool zeroLine, snapped;
  final Set<int> bright;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, half = w / 2;
    // VS:641, in whole pixels: unsnapped, the needle sits half a tick (tickSpacing / 2,
    // truncated) left of the middle tick.
    final ts = (spacing / px).round();
    final center =
        ((w / px).round() ~/ ts ~/ 2) * spacing -
        (snapped ? 0 : (ts ~/ 2) * px);
    final top = inset, bottom = size.height - inset;
    final p = Paint()..strokeCap = StrokeCap.round;
    final first = ((scroll - center) / spacing).floor() - 1;
    final last = ((scroll + w - center) / spacing).ceil() + 1;
    for (var k = first; k <= last; k++) {
      if ((min != null && k < min!) || (max != null && k > max!)) continue;
      final x = center + k * spacing - scroll;
      final a = (1 - (x - half).abs() / half).clamp(0.0, 1.0);
      if ((zeroLine && k == 0) || bright.contains(k)) {
        p
          ..color = AmColors.w1.withValues(alpha: (a + 1) / 2)
          ..strokeWidth = _whole(1.5);
      } else {
        p
          ..color = (k % 5 == 0 ? AmColors.w1 : _d1).withValues(alpha: a)
          ..strokeWidth = _whole(0.5);
      }
      canvas.drawLine(Offset(x, top), Offset(x, bottom), p);
    }
    final v = (scroll / spacing).round();
    final x = center + v * spacing - scroll;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = needle
        ..strokeWidth = _whole(1.5),
    );
  }

  double _whole(double dp) => math.max(1, (dp / px).floorToDouble()) * px;

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.scroll != scroll ||
      old.spacing != spacing ||
      old.snapped != snapped ||
      old.needle != needle ||
      old.min != min ||
      old.max != max ||
      old.zeroLine != zeroLine ||
      !setEquals(old.bright, bright);
}

/// The value box beside a spinner: 45 dp tall on round_rect4dp_bl1_20 (#33000000), the text at
/// its end, shrunk from 14 to fit.
class AmValueBox extends StatelessWidget {
  const AmValueBox({
    super.key,
    required this.text,
    required this.onTap,
    required this.label,
    this.width = 56,
  });

  final String text, label;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    value: text,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        height: 45,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: AlignmentDirectional.centerEnd,
        decoration: BoxDecoration(
          color: const Color(0x33000000),
          borderRadius: BorderRadius.circular(4),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            style: const TextStyle(fontSize: 14, color: AmColors.w1),
          ),
        ),
      ),
    ),
  );
}

/// AM's SwitchCompat (Widget.AppCompat.CompoundButton.Switch under AppTheme): a 20 dp thumb
/// over a 14 dp track, the track black at 30% when off; on, both take colorAccent #29e59c, the
/// track at 30%. Sizes were measured on AM; the drawables are shrunk out of the APK.
class AmSwitch extends StatelessWidget {
  const AmSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: SizedBox(
        width: 46,
        height: 40,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value ? 1 : 0),
          duration: const Duration(milliseconds: 150),
          builder: (_, t, _) => CustomPaint(painter: _SwitchPainter(t)),
        ),
      ),
    ),
  );
}

class _SwitchPainter extends CustomPainter {
  _SwitchPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // Measured on AM at 3x: track 23 dp, ending 11.3 dp inside the view; the thumb's centre
    // 1.7 dp inside either end.
    final cy = size.height / 2, r = size.width - 11.3;
    final on = Color.lerp(const Color(0xffececec), AmColors.accentMed, t)!;
    final track = Color.lerp(
      const Color(0x4d000000),
      AmColors.accentMed.withValues(alpha: 0.3),
      t,
    )!;
    canvas.drawRRect(
      RRect.fromLTRBR(r - 23, cy - 7, r, cy + 7, const Radius.circular(7)),
      Paint()..color = track,
    );
    final x = r - 21.3 + 19.6 * t;
    canvas.drawCircle(
      Offset(x, cy + 1),
      10,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawCircle(Offset(x, cy), 10, Paint()..color = on);
  }

  @override
  bool shouldRepaint(_SwitchPainter old) => old.t != t;
}

/// A settings row's 75 dp label: tapping it makes its value the target of the keyframe and
/// graph buttons, shown in Y1 on A11 with the keyframe sign (ic_keyframe_sign) in Y1. The sign
/// shows when the value is keyed.
class AmSettingLabel extends StatelessWidget {
  const AmSettingLabel({
    super.key,
    required this.text,
    required this.selected,
    required this.keyed,
    required this.onTap,
    this.normal = amS10,
    this.height = 45,
  });

  final String text;
  final bool selected, keyed;
  final VoidCallback onTap;

  /// The unselected background: S10 in the shadow list, P11 at 30% in a border.
  final Color normal;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: text,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 75,
        height: height,
        // layout_margin only offsets the label's own constraints: the view after it starts
        // at the label's edge, so the end margin takes no room.
        margin: const EdgeInsets.fromLTRB(3, 3, 0, 3),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: selected ? AmColors.a11 : normal,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Stack(
          children: [
            Center(
              // Autosized from 8 to 12 dp, two lines at most.
              child: Text(
                text,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: selected ? AmColors.y1 : AmColors.w1,
                ),
              ),
            ),
            if (keyed)
              Positioned(
                left: 0,
                top: 0,
                child: AmIcon(
                  'ic_keyframe_sign',
                  color: selected
                      ? AmColors.y1
                      : AmColors.w1.withValues(alpha: 0.5),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// AM's selector row buttons (effect_setting_selector): up to seven 27.5 dp buttons with 1 dp
/// gaps in a 5 dp round card, P11 or P10 when chosen, text W1 or Y1.
class AmSelector extends StatelessWidget {
  const AmSelector({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(3),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 27.5,
        child: Row(
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 1),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == selected,
                  child: GestureDetector(
                    onTap: () => onSelect(i),
                    child: Container(
                      color: i == selected ? amP10 : amP11,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        // Buttons in AM's theme are textAllCaps.
                        child: Text(
                          options[i].toUpperCase(),
                          style: TextStyle(
                            fontSize: 14,
                            color: i == selected ? AmColors.y1 : AmColors.w1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// AlightSlider in alightSliderNormal (effect_setting_slider): an 18 dp W1 thumb on a 2.5 dp P3
/// track, Y1 from [origin] to the value, 1 dp P3 tick marks above and below. Values are in the
/// caller's units; a drag starts past half the touch slop, with no tap-to-jump.
class AmSlider extends StatefulWidget {
  const AmSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.origin = 0,
    this.ticks = const [],
    this.onStart,
    this.onEnd,
  });

  final double value, min, max, step, origin;
  final List<double> ticks;
  final ValueChanged<double> onChanged;
  final VoidCallback? onStart, onEnd;

  @override
  State<AmSlider> createState() => _AmSliderState();
}

class _AmSliderState extends State<AmSlider> {
  static const _thumb = 18.0;
  double? _start;
  bool _dragging = false;

  /// AS.k2h with no snap values: the value under x, floored to the step, clamped.
  double _at(double x, double w) {
    final b = widget;
    final v = (b.min + (x - _thumb / 2) * (b.max - b.min) / (w - _thumb))
        .clamp(b.min, b.max);
    return (b.min + ((v - b.min) / b.step).floor() * b.step).clamp(b.min, b.max);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Listener(
      onPointerDown: (e) {
        _start = e.localPosition.dx;
        _dragging = false;
      },
      onPointerMove: (e) {
        if (_start == null) return;
        if (!_dragging) {
          if ((e.localPosition.dx - _start!).abs() <= kTouchSlop / 2) return;
          _dragging = true;
          widget.onStart?.call();
        }
        widget.onChanged(_at(e.localPosition.dx, c.maxWidth));
      },
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      child: CustomPaint(
        size: Size(c.maxWidth, c.maxHeight),
        painter: _SliderPainter(widget),
      ),
    ),
  );

  void _stop() {
    _start = null;
    if (_dragging) widget.onEnd?.call();
    _dragging = false;
  }
}

class _SliderPainter extends CustomPainter {
  _SliderPainter(this.s);
  final AmSlider s;

  @override
  void paint(Canvas canvas, Size size) {
    const thumb = _AmSliderState._thumb;
    final w = size.width, h = size.height;
    double x(double v) =>
        thumb / 2 + (v - s.min) * (w - thumb) / math.max(1e-9, s.max - s.min);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = amP3
      ..strokeWidth = 1;
    for (final t in s.ticks) {
      canvas.drawLine(Offset(x(t), h / 8), Offset(x(t), h / 4), p);
      canvas.drawLine(Offset(x(t), h * 3 / 4), Offset(x(t), h * 7 / 8), p);
    }
    p.strokeWidth = 2.5;
    canvas.drawLine(Offset(thumb / 2, h / 2), Offset(w - thumb / 2, h / 2), p);
    p.color = AmColors.y1;
    // AS.omz raises a value below min to min.
    canvas.drawLine(Offset(x(math.max(s.origin, s.min)), h / 2), Offset(x(s.value), h / 2), p);
    canvas.drawCircle(
      Offset(x(s.value), h / 2),
      thumb / 2,
      Paint()..color = AmColors.w1,
    );
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.s.value != s.value ||
      old.s.min != s.min ||
      old.s.max != s.max ||
      old.s.origin != s.origin ||
      !listEquals(old.s.ticks, s.ticks);
}

/// swm.BTh for FLOAT and ANGLE values: the decimals follow [step]; an angle ends in º and, past
/// ±360, shows only what is left after whole turns (the turns are in [amTurnsText]).
String amParamText(double v, double step, {bool angle = false}) {
  final d = step < 9e-5
      ? 5
      : step < 9e-4
      ? 4
      : step < 0.009
      ? 3
      : step < 0.09
      ? 2
      : step < 0.9
      ? 1
      : 0;
  final m = !angle
      ? v
      : v > 360
      ? v % 360
      : v < -360
      ? -((-v) % 360)
      : v;
  final t = d == 0 ? '${m.round()}' : m.toStringAsFixed(d);
  return angle ? '$tº' : t;
}

/// propertyValueAux beside an angle: `N× + ` past 360, `-N×` past -360, else none.
String? amTurnsText(double v) => v > 360
    ? '${(v / 360).floor()}× + '
    : v < -360
    ? '-${(-v / 360).floor()}×'
    : null;
