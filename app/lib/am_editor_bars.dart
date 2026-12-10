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
    this.onLongPress,
    this.color,
    this.width,
  });

  final String icon, tooltip;
  final VoidCallback? onPressed, onLongPress;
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
          onLongPress: onLongPress,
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
    this.onRename,
    this.titleScaler = TextScaler.noScaling,
    this.exitTooltip = 'Back to projects',
  });

  final String title, exitTooltip;
  final VoidCallback onExit;
  final VoidCallback? onSettings, onShare;

  /// Makes the title AM's projectTitle field, which renames the project on Done.
  final ValueChanged<String>? onRename;

  /// actionBarTextSize is in sp: the system font size applies to the title.
  final TextScaler titleScaler;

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
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: titleScaler),
            child: onRename != null
                ? _TitleField(title: title, onRename: onRename!)
                : Text(
                    title.isEmpty ? '(No Title)' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: title.isEmpty ? AmColors.d2 : AmColors.w1,
                    ),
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

/// AM's projectTitle, a SettingEditText: 4 dp insets, a 1 dp underline 9 dp above the bar's
/// bottom that turns into a 2 dp accent line while focused; Done or Back renames.
class _TitleField extends StatefulWidget {
  const _TitleField({required this.title, required this.onRename});

  final String title;
  final ValueChanged<String> onRename;

  @override
  State<_TitleField> createState() => _TitleFieldState();
}

class _TitleFieldState extends State<_TitleField> {
  static const _accent = Color(0xff29e59c);
  late final _text = TextEditingController(text: widget.title);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(_TitleField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.title != _text.text) {
      _text.text = widget.title;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_text.text != widget.title) widget.onRename(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextField(
              controller: _text,
              focusNode: _focus,
              maxLines: 1,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _focus.unfocus(),
              onTapOutside: (_) => _focus.unfocus(),
              cursorColor: _accent,
              style: const TextStyle(fontSize: 14, color: AmColors.w1),
              textAlignVertical: TextAlignVertical.center,
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '(No Title)',
                hintStyle: TextStyle(fontSize: 14, color: AmColors.d2),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 32.7,
            height: focused ? 2 : 1,
            child: IgnorePointer(
              child: ColoredBox(
                color: focused ? _accent : const Color(0xff0a0b10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The 46 dp bar between the preview and the timeline: seven equal cells.
class AmPlayBar extends StatelessWidget {
  const AmPlayBar({
    super.key,
    required this.playing,
    required this.looping,
    required this.onToggleLoop,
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

  /// AM's loop play, switched by a long press on Play while stopped.
  final bool looping;
  final VoidCallback onToggleLoop;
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
          // EditActivity swaps the layout's ac_ic_play for these as soon as it starts.
          Expanded(
            child: AmIconButton(
              icon: switch ((playing, looping)) {
                (true, true) => 'ic_autoreplay_pause',
                (true, false) => 'ic_pause_white_24dp',
                (false, true) => 'ac_ic_play_repeat',
                (false, false) => 'ic_play_arrow_white_24dp',
              },
              tooltip: playing ? 'Pause (Space)' : 'Play (Space)',
              onPressed: onPlay,
              onLongPress: playing ? null : onToggleLoop,
            ),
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
