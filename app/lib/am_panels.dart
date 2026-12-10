// The panels AM shows for a selected layer: fragment_element_edit.xml (the tool grid) and the
// settings frame of fragment_settings_base.xml that its tools open.
import 'package:flutter/material.dart';

import 'am_editor_bars.dart';
import 'am_ui.dart';
import 'core/am_render.dart';

const _s3 = Color(0xff626575);
const _s10 = Color(0xff262a3c);
const _p6 = Color(0xff9d9fa5);
const _subPanelBg = Color(0x1affffff);

/// The tools a layer's panel opens.
enum AmTool { moveTransform, colorFill, borderShadow, blendingOpacity }

/// The 42 dp bar that replaces the project bar while a layer is selected
/// (fragment_element_actionbar.xml).
class AmElementBar extends StatelessWidget {
  const AmElementBar({
    super.key,
    required this.layer,
    required this.onBack,
    required this.onRename,
    required this.onDelete,
    required this.onDuplicate,
    required this.onToggleHidden,
  });

  final Layer layer;
  final VoidCallback onBack, onRename, onDelete, onDuplicate, onToggleHidden;

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    color: AmColors.a9,
    child: Row(
      children: [
        AmIconButton(
          icon: 'ac_ic_back',
          tooltip: 'Back to layers',
          onPressed: onBack,
          width: 40,
        ),
        Expanded(
          child: Tooltip(
            message: 'Rename',
            child: InkWell(
              onTap: onRename,
              child: SizedBox(
                height: 42,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    layer.label.isEmpty ? '(Unnamed Layer)' : layer.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: layer.label.isEmpty ? AmColors.d2 : AmColors.w1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        // shortcut: layer parenting has no op in core yet.
        const AmIconButton(
          icon: 'ic_layer_parent',
          tooltip: 'Parent',
          onPressed: null,
          width: 40,
        ),
        const SizedBox(width: 6),
        AmIconButton(
          icon: 'ac_ic_delete',
          tooltip: 'Delete',
          onPressed: onDelete,
          width: 40,
        ),
        const SizedBox(width: 1),
        PopupMenuButton<String>(
          tooltip: 'More',
          color: AmColors.s8,
          onSelected: (a) =>
              a == 'duplicate' ? onDuplicate() : onToggleHidden(),
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'duplicate',
              child: Text('Duplicate', style: TextStyle(color: AmColors.w1)),
            ),
            PopupMenuItem(
              value: 'hide',
              child: Text(
                layer.hidden ? 'Show' : 'Hide',
                style: const TextStyle(color: AmColors.w1),
              ),
            ),
          ],
          child: const SizedBox(
            width: 40,
            height: 42,
            child: Center(child: AmIcon('ic_more')),
          ),
        ),
      ],
    ),
  );
}

/// AM's PanelButton: an S8 rounded box with an icon over a small light label.
class _PanelButton extends StatelessWidget {
  const _PanelButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.iconSize = 32,
    this.radius = const BorderRadius.all(Radius.circular(4)),
  });

  final String icon;
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double iconSize;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip ?? label ?? icon,
      child: Material(
        color: AmColors.s8,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          highlightColor: AmColors.a11,
          splashColor: Colors.transparent,
          onTap: onPressed,
          child: Opacity(
            opacity: enabled ? 1 : 0.35,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AmIcon(icon, height: iconSize, color: AmColors.w1),
                  if (label != null)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label!,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w300,
                          color: _s3,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The 200 dp tool grid for a selected layer. Buttons AM hides for a layer type keep their
/// place, as AM makes them invisible rather than gone.
class AmElementPanel extends StatelessWidget {
  const AmElementPanel({
    super.key,
    required this.layer,
    required this.inRange,
    required this.onTool,
    required this.onTrimStart,
    required this.onTrimEnd,
    required this.onSplit,
  });

  final Layer layer;

  /// Whether the playhead is inside the layer, where AM offers trimming.
  final bool inRange;
  final ValueChanged<AmTool> onTool;
  final VoidCallback onTrimStart, onTrimEnd, onSplit;

  @override
  Widget build(BuildContext context) {
    final k = layer.kind;
    final visual = !const ['audio', 'camera', 'null'].contains(k);
    final transform = k != 'audio';
    final middle = switch (k) {
      'shape' when layer.live => ('ac_add_shape', 'Edit Shape', 28.0),
      'shape' => ('ac_ic_editpoint', 'Edit Points', 32.0),
      'text' => ('ac_edit_text', 'Edit Text', 28.0),
      'drawing' => ('ac_ic_edit_freedraw', 'Edit Drawing', 32.0),
      'group' => ('ac_ic_editcomp', 'Edit Group', 32.0),
      'camera' => ('ic_camera_options', 'Camera Options', 32.0),
      _ => null,
    };
    Widget slot(bool shown, Widget child) => Expanded(
      child: Visibility.maintain(visible: shown, child: child),
    );
    const gap = SizedBox(width: 6);
    return Container(
      height: 200,
      color: AmColors.a9,
      padding: const EdgeInsets.fromLTRB(22, 15, 22, 17),
      child: Column(
        children: [
          SizedBox(
            height: 38,
            child: Row(
              children: [
                // shortcut: speed and the audio panel have no op in core yet.
                const Expanded(
                  child: _PanelButton(
                    icon: 'ac_ic_speed',
                    label: null,
                    onPressed: null,
                  ),
                ),
                gap,
                Expanded(
                  child: _PanelButton(
                    icon: 'ac_ic_trimleft',
                    label: null,
                    tooltip: 'Trim Start',
                    iconSize: 23,
                    onPressed: inRange ? onTrimStart : null,
                    radius: const BorderRadius.horizontal(
                      left: Radius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 1),
                Expanded(
                  child: _PanelButton(
                    icon: 'ac_ic_split',
                    label: null,
                    tooltip: 'Split',
                    onPressed: inRange ? onSplit : null,
                    radius: BorderRadius.zero,
                  ),
                ),
                const SizedBox(width: 1),
                Expanded(
                  child: _PanelButton(
                    icon: 'ac_ic_trimright',
                    label: null,
                    tooltip: 'Trim End',
                    iconSize: 23,
                    onPressed: inRange ? onTrimEnd : null,
                    radius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
                gap,
                const Expanded(
                  child: _PanelButton(
                    icon: 'ic_no_audio',
                    label: null,
                    iconSize: 22,
                    onPressed: null,
                  ),
                ),
              ],
            ),
          ),
          if (visual) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 57,
              child: Row(
                children: [
                  slot(
                    true,
                    _PanelButton(
                      icon: 'ac_ic_colorfill',
                      label: 'Color & Fill',
                      onPressed: layer.props.containsKey('fill_color')
                          ? () => onTool(AmTool.colorFill)
                          : null,
                    ),
                  ),
                  gap,
                  slot(
                    true,
                    _PanelButton(
                      icon: 'ac_ic_bordersh',
                      label: 'Border & Shadow',
                      onPressed: layer.edges.containsKey('shadow')
                          ? () => onTool(AmTool.borderShadow)
                          : null,
                    ),
                  ),
                  gap,
                  slot(
                    true,
                    _PanelButton(
                      icon: 'ac_ic_blendop',
                      label: 'Blending & Opacity',
                      onPressed: () => onTool(AmTool.blendingOpacity),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ] else
            const SizedBox(height: 10),
          if (transform)
            SizedBox(
              height: visual ? 57 : 120,
              child: Row(
                children: [
                  slot(
                    true,
                    _PanelButton(
                      icon: 'ac_ic_movetransform',
                      label: 'Move & Transform',
                      onPressed: () => onTool(AmTool.moveTransform),
                    ),
                  ),
                  if (middle != null) ...[
                    gap,
                    slot(
                      true,
                      _PanelButton(
                        icon: middle.$1,
                        label: middle.$2,
                        iconSize: middle.$3,
                        onPressed: null,
                      ),
                    ),
                  ],
                  gap,
                  slot(
                    true,
                    const _PanelButton(
                      icon: 'ac_ic_effects',
                      label: 'Effects',
                      onPressed: null,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The settings bar a tool shows on top (fragment_setting_actionbar.xml).
class AmSettingBar extends StatelessWidget {
  const AmSettingBar({super.key, required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    color: AmColors.s8,
    child: Row(
      children: [
        AmIconButton(
          icon: 'ac_ic_back',
          tooltip: 'Back',
          onPressed: onBack,
          width: 40,
        ),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, color: AmColors.w1),
          ),
        ),
      ],
    ),
  );
}

/// One tab of a settings frame: its icon and the value it edits.
class AmSettingTab {
  const AmSettingTab(this.icon, this.tooltip, this.prop);
  final String icon, tooltip, prop;
}

/// fragment_settings_base.xml: a 60 dp column of actions on the left, the tabs on the right, and
/// the tab's content between them.
class AmSettingsFrame extends StatelessWidget {
  const AmSettingsFrame({
    super.key,
    required this.tabs,
    required this.tab,
    required this.onTab,
    required this.onBack,
    required this.keyframeHere,
    required this.onKeyframe,
    required this.easing,
    required this.onEasing,
    required this.child,
  });

  final List<AmSettingTab> tabs;
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onBack;

  /// Whether the current tab's value has a keyframe at the playhead.
  final bool keyframeHere;
  final VoidCallback? onKeyframe;

  /// The easing of the keyframe at the playhead, or null.
  final String? easing;
  final ValueChanged<String> onEasing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget column(List<Widget> cells) => SizedBox(
      width: 60,
      child: Column(
        children: [for (final c in cells) SizedBox(height: 50, child: c)],
      ),
    );
    return Container(
      height: 200,
      color: AmColors.a9,
      child: Row(
        children: [
          column([
            AmIconButton(
              icon: 'ac_ic_back',
              tooltip: 'Back',
              onPressed: onBack,
            ),
            AmIconButton(
              icon: keyframeHere
                  ? 'ac_ic_delete_keyframe'
                  : 'ac_ic_add_keyframe',
              tooltip: keyframeHere ? 'Remove keyframe' : 'Add keyframe',
              onPressed: onKeyframe,
              color: AmColors.w1,
            ),
            PopupMenuButton<String>(
              tooltip: 'Easing',
              enabled: easing != null,
              color: AmColors.s8,
              onSelected: onEasing,
              itemBuilder: (_) => [
                for (final e in {...amEasings.keys, ?easing})
                  PopupMenuItem(
                    value: e,
                    child: Text(
                      amEasings[e] ?? 'Custom',
                      style: TextStyle(
                        color: e == easing ? AmColors.y1 : AmColors.w1,
                      ),
                    ),
                  ),
              ],
              child: Opacity(
                opacity: easing != null ? 1 : 0.3,
                child: const Center(
                  child: AmIcon('ac_ic_anim_curve', color: AmColors.w1),
                ),
              ),
            ),
            // shortcut: AM's tool overflow menu (copy values, reset) is not built yet.
            const AmIconButton(
              icon: 'ac_ic_overflow_horiz',
              tooltip: 'More',
              onPressed: null,
              color: AmColors.w1,
            ),
          ]),
          Container(width: 0.7, color: AmColors.a11),
          Expanded(
            child: ColoredBox(
              color: _subPanelBg,
              child: ColoredBox(color: _s10, child: child),
            ),
          ),
          Container(width: 0.7, color: AmColors.a11),
          column([
            for (var i = 0; i < tabs.length; i++)
              Padding(
                padding: const EdgeInsets.all(2),
                child: Tooltip(
                  message: tabs[i].tooltip,
                  child: Material(
                    color: i == tab ? AmColors.a11 : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => onTab(i),
                      child: Center(
                        child: AmIcon(
                          tabs[i].icon,
                          color: i == tab ? AmColors.y1 : AmColors.w1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

/// Easing presets in AM's text form; values come from AM's own exports.
const amEasings = {
  'linear': 'Linear',
  'cubicBezier 0.42 0.0 0.58 1.0': 'Ease in-out',
  'cubicBezier 0.42 0.0 1.0 1.0': 'Ease in',
  'cubicBezier 0.0 0.0 0.58 1.0': 'Ease out',
};

/// A row of AM value boxes (63 × 25 dp, S9) with small captions under them; tapping one asks
/// for a new number. Boxes in one group touch, as X and Y do.
class AmValueBoxes extends StatelessWidget {
  const AmValueBoxes({super.key, required this.groups, required this.onEdit});

  /// Groups of (caption, shown text) pairs.
  final List<List<(String, String)>> groups;

  /// Called with the group and the index in it.
  final void Function(int group, int index) onEdit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var g = 0; g < groups.length; g++) ...[
          if (g > 0) const SizedBox(width: 7),
          for (var i = 0; i < groups[g].length; i++)
            _box(groups[g][i], g, i, groups[g].length),
        ],
      ],
    ),
  );

  Widget _box((String, String) v, int g, int i, int n) {
    final radius = BorderRadius.horizontal(
      left: Radius.circular(i == 0 ? 5 : 0),
      right: Radius.circular(i == n - 1 ? 5 : 0),
    );
    return Column(
      children: [
        Tooltip(
          message: 'Edit ${v.$1}',
          child: Material(
            color: AmColors.s9,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: () => onEdit(g, i),
              child: SizedBox(
                width: 63,
                height: 25,
                child: Center(
                  child: Text(
                    v.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: AmColors.w1),
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(v.$1, style: const TextStyle(fontSize: 6, color: _p6)),
      ],
    );
  }
}

/// The swipe area of the Move tab, with AM's guide text and corner marks.
class AmTrackpad extends StatelessWidget {
  const AmTrackpad({
    super.key,
    required this.guide,
    required this.onPan,
    required this.onPanEnd,
    required this.top,
  });

  final String guide;
  final ValueChanged<Offset> onPan;
  final VoidCallback onPanEnd;
  final Widget top;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanUpdate: (d) => onPan(d.delta),
    onPanEnd: (_) => onPanEnd(),
    child: Stack(
      children: [
        const Positioned(
          left: 8,
          top: 8,
          child: AmIcon('ic_transform_guide_topleft'),
        ),
        const Positioned(
          right: 8,
          top: 8,
          child: AmIcon('ic_transform_guide_topright'),
        ),
        const Positioned(
          left: 8,
          bottom: 8,
          child: AmIcon('ic_transform_guide_bottomleft'),
        ),
        const Positioned(
          right: 8,
          bottom: 8,
          child: AmIcon('ic_transform_guide_bottomright'),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              guide,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _p6, fontSize: 14),
            ),
          ),
        ),
        Positioned(left: 0, right: 0, top: 0, child: top),
      ],
    ),
  );
}
