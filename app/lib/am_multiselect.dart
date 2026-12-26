// AM's multi-select mode (re/notes/multiselect-spec.md): the green bar over the nav bar, the
// time bar over the timeline, and the edits their buttons make.
import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';

/// A selected layer with what the actions read: its bounds in the scene at the playhead
/// (`[left, top, right, bottom]`, null for layers that draw nothing) and its location there.
typedef Picked = ({Layer layer, List<double>? bounds});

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
    ('left', 'ic_align_left_screen_bl', 'محاذاة لليسار'),
    ('hcenter', 'ic_align_centerhorizontally_screen_bl', 'توسيط'),
    ('right', 'ic_align_right_screen_bl', 'محاذاة لليمين'),
    ('top', 'ic_align_top_screen_bl', 'محاذاة لأعلى'),
    ('vcenter', 'ic_align_centervertically_screen_bl', 'توسيط رأسي'),
    ('bottom', 'ic_align_bottom_screen_bl', 'محاذاة لأسفل'),
    (
      'vdistribute',
      'ic_align_distribute_vertically_screen_bl',
      'توزيع رأسي',
    ),
    (
      'hdistribute',
      'ic_align_distribute_horizontally_screen_bl',
      'توزيع أفقي',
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
          child: _button('ac_ic_cancel', 'إلغاء', onCancel, tint: _ink),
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
                          'المزيد',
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
                      ('group', 'ac_ic_groupelements', 'تجميع', _ink),
                      ('mask', 'ic_masking_group_bl', 'تجميع وقناع', null),
                      (
                        'exclude',
                        'ic_exclude_group_bl',
                        'تجميع واستبعاد',
                        null,
                      ),
                      ('delete', 'ac_ic_delete', 'حذف', _ink),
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
                        'محاذاة',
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
                    'تمديد إلى المؤشر',
                  ),
                  _button('move_left', 'ic_left_move', 'نقل إلى مؤشر التشغيل'),
                ],
                TimeBarMode.inside => [
                  _button('trim_start', 'ac_ic_trimleft', 'قص البداية'),
                  _button('split', 'ac_ic_split', 'تقسيم'),
                  _button('trim_end', 'ac_ic_trimright', 'قص النهاية'),
                ],
                TimeBarMode.afterAll => [
                  _button(
                    'expand_end',
                    'ic_right_expand',
                    'تمديد إلى المؤشر',
                  ),
                  _button('move_right', 'ic_right_move', 'نقل إلى مؤشر التشغيل'),
                ],
              })
                Expanded(child: b),
            ],
          ),
        ),
        const Spacer(),
        for (final (a, icon, tip) in [
          ('align_start', 'ic_align_left_timeline', 'محاذاة أوقات البداية'),
          (
            'distribute_time',
            'ic_align_distribute_timeline',
            'توزيع زمني',
          ),
          ('align_end', 'ic_align_right_timeline', 'محاذاة أوقات النهاية'),
        ])
          SizedBox(width: 40, child: _button(a, icon, tip)),
      ],
    ),
  );
}
