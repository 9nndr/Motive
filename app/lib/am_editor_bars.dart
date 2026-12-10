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
    required this.onSettings,
    required this.onShare,
    this.exitTooltip = 'Back to projects',
  });

  final String title, exitTooltip;
  final VoidCallback onExit;
  final VoidCallback? onSettings, onShare;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 42,
    child: Row(
      children: [
        AmIconButton(
          icon: 'ic_exitproject',
          tooltip: exitTooltip,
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
        AmIconButton(
          icon: 'ac_ic_settings',
          tooltip: 'Project settings',
          onPressed: onSettings,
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
    required this.copyPaste,
    required this.previewOpen,
    required this.onPreviewModes,
  });

  final bool playing;
  final VoidCallback? onUndo, onRedo, onPrevFrame, onPlay, onNextFrame;

  /// The entries of AM's copy and paste menu: a label and its action, or null for a note.
  final List<(String, VoidCallback?)> Function() copyPaste;
  final bool previewOpen;
  final VoidCallback onPreviewModes;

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
          Expanded(
            child: PopupMenuButton<VoidCallback>(
              tooltip: 'Copy and paste',
              color: AmColors.s8,
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                for (final (label, f) in copyPaste())
                  PopupMenuItem(
                    value: f,
                    enabled: f != null,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: f == null ? AmColors.s1 : AmColors.w1,
                      ),
                    ),
                  ),
              ],
              child: const Center(child: AmIcon('ic_layer_copy_paste_menu')),
            ),
          ),
          Expanded(
            child: AmIconButton(
              icon: previewOpen
                  ? 'ic_viewmode_panel_open'
                  : 'ic_viewmode_panel_close',
              tooltip: 'Preview modes',
              onPressed: onPreviewModes,
            ),
          ),
        ],
      ),
    );
  }
}
