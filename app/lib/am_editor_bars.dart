// The bars of AM's edit screen, after res/layout/activity_edit_navbar.xml and
// activity_edit_playbar.xml.
import 'package:flutter/material.dart';

import 'am_ui.dart';

/// A borderless icon button the way AM's ImageButtons look: no ripple shape, a dimmed icon when
/// it cannot be used.
class AmIconButton extends StatelessWidget {
  const AmIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.width,
  });

  final String icon, tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final child = Opacity(
      opacity: onPressed == null ? 0.3 : 1,
      child: Center(child: AmIcon(icon, color: color)),
    );
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: width,
        child: InkResponse(
          onTap: onPressed,
          radius: 22,
          child: Semantics(
            button: true,
            enabled: onPressed != null,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The 42 dp bar on top: back to the projects, the title, settings and share.
class AmNavBar extends StatelessWidget {
  const AmNavBar({
    super.key,
    required this.title,
    required this.onExit,
    required this.onShare,
  });

  final String title;
  final VoidCallback onExit;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 42,
    child: Row(
      children: [
        AmIconButton(
          icon: 'ic_exitproject',
          tooltip: 'Back to projects',
          onPressed: onExit,
          width: 40,
        ),
        Expanded(
          child: Text(
            title.isEmpty ? '(No Title)' : title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              color: title.isEmpty ? AmColors.d2 : AmColors.w1,
            ),
          ),
        ),
        // shortcut: project settings (size, fps, background) have no op in core yet.
        const AmIconButton(
          icon: 'ac_ic_settings',
          tooltip: 'Project settings',
          onPressed: null,
          color: AmColors.w1,
          width: 40,
        ),
        AmIconButton(
          icon: 'ac_ic_share',
          tooltip: 'Export & Share',
          onPressed: onShare,
          width: 40,
        ),
      ],
    ),
  );
}

/// The 46 dp bar between the preview and the timeline: seven equal cells.
class AmPlayBar extends StatelessWidget {
  const AmPlayBar({
    super.key,
    required this.playing,
    required this.onUndo,
    required this.onRedo,
    required this.onPrevFrame,
    required this.onPlay,
    required this.onNextFrame,
  });

  final bool playing;
  final VoidCallback? onUndo, onRedo, onPrevFrame, onPlay, onNextFrame;

  @override
  Widget build(BuildContext context) {
    Widget cell(String icon, String tip, VoidCallback? f) => Expanded(
      child: AmIconButton(icon: icon, tooltip: tip, onPressed: f),
    );
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          cell('ic_edit_undo', 'Undo', onUndo),
          cell('ic_edit_redo', 'Redo', onRedo),
          cell('ic_edit_prevframe', 'Previous frame', onPrevFrame),
          cell(
            playing ? 'ic_pause_white_24dp' : 'ac_ic_play',
            playing ? 'Pause (Space)' : 'Play (Space)',
            onPlay,
          ),
          cell('ic_edit_nextframe', 'Next frame', onNextFrame),
          // shortcut: layer copy and paste and the preview modes are not built yet.
          cell('ic_layer_copy_paste_menu', 'Copy and paste', null),
          cell('ic_viewmode_panel_close', 'Preview modes', null),
        ],
      ),
    );
  }
}
