// AM's multi-select mode (re/notes/multiselect-spec.md): the green bar over the nav bar, the
// time bar over the timeline, and the edits their buttons make.
import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';

/// A selected layer with what the actions read: its bounds in the scene at the playhead
/// (`[left, top, right, bottom]`, null for layers that draw nothing) and its location there.
typedef Picked = ({Layer layer, List<double>? bounds, List<double> location});

/// 2.1-2.2: the bar that covers the nav bar, 42 dp on Y1. [alignPage] shows the align page.
class AmSelectBar extends StatelessWidget {
  const AmSelectBar({
    super.key,
    required this.count,
    required this.alignPage,
    required this.onPage,
    required this.onCancel,
    required this.onAction,
  });

  final int count;
  final bool alignPage;
  final ValueChanged<bool> onPage;
  final VoidCallback onCancel;

  /// One of `group`, `mask`, `exclude`, `delete` or an [alignActions] key.
  final ValueChanged<String> onAction;

  static const _ink = Color(0xff0e1317);

  /// The align page in AM's order: action, icon, label.
  static const alignActions = [
    ('left', 'ic_align_left_screen_bl', 'Align left'),
    ('hcenter', 'ic_align_centerhorizontally_screen_bl', 'Align centers'),
    ('right', 'ic_align_right_screen_bl', 'Align right'),
    ('top', 'ic_align_top_screen_bl', 'Align top'),
    ('vcenter', 'ic_align_centervertically_screen_bl', 'Align middles'),
    ('bottom', 'ic_align_bottom_screen_bl', 'Align bottom'),
    (
      'vdistribute',
      'ic_align_distribute_vertically_screen_bl',
      'Distribute vertically',
    ),
    (
      'hdistribute',
      'ic_align_distribute_horizontally_screen_bl',
      'Distribute horizontally',
    ),
  ];

  Widget _button(String icon, String tip, VoidCallback onTap, {Color? tint}) =>
      Tooltip(
        message: tip,
        child: InkResponse(
          onTap: onTap,
          child: Center(child: AmIcon(icon, color: tint)),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    color: AmColors.y1,
    child: Row(
      children: [
        SizedBox(
          width: 40,
          child: _button('ac_ic_cancel', 'Cancel', onCancel, tint: _ink),
        ),
        Expanded(
          child: alignPage
              ? Row(
                  children: [
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 2,
                        child: _button(
                          'ic_multiselect_cue',
                          'More',
                          () => onPage(false),
                        ),
                      ),
                    ),
                    for (final (a, icon, tip) in alignActions)
                      Expanded(child: _button(icon, tip, () => onAction(a))),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$count layer${count == 1 ? '' : 's'} selected',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, color: _ink),
                      ),
                    ),
                    for (final (a, icon, tip, tint) in [
                      ('group', 'ac_ic_groupelements', 'Group', _ink),
                      ('mask', 'ic_masking_group_bl', 'Group and Mask', null),
                      (
                        'exclude',
                        'ic_exclude_group_bl',
                        'Group and Exclude',
                        null,
                      ),
                      ('delete', 'ac_ic_delete', 'Delete', _ink),
                    ])
                      SizedBox(
                        width: 40,
                        child: _button(
                          icon,
                          tip,
                          () => onAction(a),
                          tint: tint,
                        ),
                      ),
                    SizedBox(
                      width: 40,
                      child: _button(
                        'ic_multiselect_cue',
                        'Align',
                        () => onPage(true),
                        tint: _ink,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );
}

/// 2.3: which left buttons the time bar shows for the playhead (EditActivity.RjZ).
enum TimeBarMode { beforeAll, inside, afterAll }

TimeBarMode timeBarMode(List<Layer> sel, int frameStart, int frameEnd) {
  if (sel.isEmpty) return TimeBarMode.beforeAll;
  final first = sel.map((l) => l.startMs).reduce((a, b) => a < b ? a : b);
  final last = sel.map((l) => l.endMs).reduce((a, b) => a > b ? a : b);
  if (first >= frameStart) return TimeBarMode.beforeAll;
  if (last > frameEnd) return TimeBarMode.inside;
  return TimeBarMode.afterAll;
}

/// The 42 dp bar over the timeline (S9, 5 dp corners, 6 dp inset).
class AmSelectBottomBar extends StatelessWidget {
  const AmSelectBottomBar({
    super.key,
    required this.mode,
    required this.onAction,
  });

  final TimeBarMode mode;

  /// `expand_start`, `move_left`, `expand_end`, `move_right`, `trim_start`, `split`,
  /// `trim_end`, `align_start`, `distribute_time` or `align_end`.
  final ValueChanged<String> onAction;

  Widget _button(String a, String icon, String tip) => Tooltip(
    message: tip,
    child: InkResponse(
      onTap: () => onAction(a),
      child: Center(child: AmIcon(icon)),
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    decoration: BoxDecoration(
      color: AmColors.s9,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 120,
          child: Row(
            children: [
              for (final b in switch (mode) {
                TimeBarMode.beforeAll => [
                  _button(
                    'expand_start',
                    'ic_left_expand',
                    'Extend to playhead',
                  ),
                  _button('move_left', 'ic_left_move', 'Move to playhead'),
                ],
                TimeBarMode.inside => [
                  _button('trim_start', 'ac_ic_trimleft', 'Trim start'),
                  _button('split', 'ac_ic_split', 'Split'),
                  _button('trim_end', 'ac_ic_trimright', 'Trim end'),
                ],
                TimeBarMode.afterAll => [
                  _button(
                    'expand_end',
                    'ic_right_expand',
                    'Extend to playhead',
                  ),
                  _button('move_right', 'ic_right_move', 'Move to playhead'),
                ],
              })
                Expanded(child: b),
            ],
          ),
        ),
        const Spacer(),
        for (final (a, icon, tip) in [
          ('align_start', 'ic_align_left_timeline', 'Align start times'),
          (
            'distribute_time',
            'ic_align_distribute_timeline',
            'Distribute in time',
          ),
          ('align_end', 'ic_align_right_timeline', 'Align end times'),
        ])
          SizedBox(width: 40, child: _button(a, icon, tip)),
      ],
    ),
  );
}

/// The ops one align page button makes (ik action_align_* and action_distribute_*): every
/// location keyframe moves by the same delta (translatedBy). Layers without bounds are left
/// out; too few layers make no ops.
List<Map<String, Object?>> alignOps(String action, List<Picked> all) {
  final sel = [
    for (final p in all)
      if (p.bounds != null) p,
  ];
  Map<String, Object?> move(Picked p, double dx, double dy) => {
    'op': 'translate',
    'path': p.layer.path,
    'by': [dx, dy, 0],
  };
  double minOf(int i) =>
      sel.map((p) => p.bounds![i]).reduce((a, b) => a < b ? a : b);
  double maxOf(int i) =>
      sel.map((p) => p.bounds![i]).reduce((a, b) => a > b ? a : b);
  final ops = <Map<String, Object?>>[];
  if (sel.length < 2) return ops;
  switch (action) {
    case 'left':
      final x = minOf(0);
      for (final p in sel) {
        ops.add(move(p, x - p.bounds![0], 0));
      }
    case 'right':
      final x = maxOf(2);
      for (final p in sel) {
        ops.add(move(p, x - p.bounds![2], 0));
      }
    case 'top':
      final y = minOf(1);
      for (final p in sel) {
        ops.add(move(p, 0, y - p.bounds![1]));
      }
    case 'bottom':
      final y = maxOf(3);
      for (final p in sel) {
        ops.add(move(p, 0, y - p.bounds![3]));
      }
    case 'hcenter':
      final c = (minOf(0) + maxOf(2)) / 2;
      for (final p in sel) {
        ops.add(move(p, c - (p.bounds![0] + p.bounds![2]) / 2, 0));
      }
    case 'vcenter':
      // AM's quirk (ik:738-765): the left-most location is the anchor, and the others take
      // its location's y, not a bounds middle.
      final anchor = sel.reduce(
        (a, b) => b.location[0] < a.location[0] ? b : a,
      );
      for (final p in sel) {
        ops.add(move(p, 0, anchor.location[1] - p.location[1]));
      }
    case 'vdistribute' || 'hdistribute':
      if (sel.length < 3) return ops;
      final k = action == 'vdistribute' ? 1 : 0;
      final sorted = [...sel]
        ..sort((a, b) => a.location[k].compareTo(b.location[k]));
      final (from, to) = (sorted.first.location[k], sorted.last.location[k]);
      for (var i = 1; i < sorted.length - 1; i++) {
        final d =
            from +
            (to - from) * i / (sorted.length - 1) -
            sorted[i].location[k];
        ops.add(move(sorted[i], k == 0 ? d : 0, k == 1 ? d : 0));
      }
  }
  return [
    for (final o in ops)
      if ((o['by'] as List).any((v) => v != 0)) o,
  ];
}

/// The ops one time bar button makes, with the playhead at [now] in the frame
/// [frameStart]..[frameEnd] (ik action_multi_*, action_trim_*, action_split, action_align_*).
List<Map<String, Object?>> timeOps(
  String action,
  List<Layer> sel,
  int now,
  int frameStart,
  int frameEnd,
) {
  Map<String, Object?> span(Layer l, int start) => {
    'op': 'set_timing',
    'path': l.path,
    'start_ms': start,
    'end_ms': start + l.endMs - l.startMs,
  };
  final ops = <Map<String, Object?>>[];
  switch (action) {
    case 'expand_start':
      for (final l in sel) {
        if (l.endMs - frameStart > 1 && l.startMs != frameStart) {
          ops.add({
            'op': 'drag_trim',
            'path': l.path,
            'end': false,
            'ms': frameStart,
          });
        }
      }
    case 'expand_end':
      for (final l in sel) {
        if (frameEnd - l.startMs > 1 && l.endMs != frameEnd) {
          ops.add({
            'op': 'drag_trim',
            'path': l.path,
            'end': true,
            'ms': frameEnd,
          });
        }
      }
    case 'move_left':
      for (final l in sel) {
        if (l.startMs != now) ops.add(span(l, now));
      }
    case 'move_right':
      for (final l in sel) {
        if (l.endMs != now) ops.add(span(l, now - (l.endMs - l.startMs)));
      }
    case 'trim_start':
      for (final l in sel) {
        if (l.startMs < frameStart && l.endMs > frameStart) {
          ops.add({'op': 'trim_start', 'path': l.path, 'ms': frameStart});
        }
      }
    case 'trim_end':
      for (final l in sel) {
        if (l.endMs > frameEnd && l.startMs < frameEnd) {
          ops.add({'op': 'trim_end', 'path': l.path, 'ms': frameEnd});
        }
      }
    case 'split':
      for (final l in sel) {
        if (l.startMs < frameStart && l.endMs > frameEnd) {
          ops.add({'op': 'split', 'path': l.path, 'ms': frameStart});
        }
      }
    case 'align_start':
      if (sel.length < 2) break;
      final s = sel.map((l) => l.startMs).reduce((a, b) => a < b ? a : b);
      for (final l in sel) {
        if (l.startMs != s) ops.add(span(l, s));
      }
    case 'align_end':
      if (sel.length < 2) break;
      final e = sel.map((l) => l.endMs).reduce((a, b) => a > b ? a : b);
      for (final l in sel) {
        if (l.endMs != e) ops.add(span(l, e - (l.endMs - l.startMs)));
      }
    case 'distribute_time':
      if (sel.length < 3) break;
      final sorted = [...sel]..sort((a, b) => a.startMs.compareTo(b.startMs));
      final (from, to) = (sorted.first.startMs, sorted.last.startMs);
      for (var i = 1; i < sorted.length - 1; i++) {
        final s = from + (to - from) * i ~/ (sorted.length - 1);
        if (s != sorted[i].startMs) ops.add(span(sorted[i], s));
      }
  }
  return ops;
}
