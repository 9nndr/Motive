import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/project_source.dart';

/// AM's frame rates (SceneKt.STANDARD_FRAME_RATES).
const newProjectFps = [12, 15, 18, 20, 24, 25, 30, 48, 50, 60];

/// AM's resolutions by their short side, with the names its dropdown shows.
const newProjectResolutions = {
  2160: '2160p (4k)',
  1440: '1440p (QHD)',
  1080: '1080p (FHD)',
  720: '720p (HD)',
  540: '540p (SD)',
  360: '360p',
  270: '270p',
};

/// AM's preset ratios, in the order of create_project_fragment.xml.
const newProjectRatios = [(16, 9), (9, 16), (4, 5), (1, 1), (4, 3)];

/// AM's background choices (persist/Tuh.B, scene/SolidColor), as `#AARRGGBB`.
const newProjectBackgrounds = {
  'Black': 'ff000000',
  'White': 'ffffffff',
  'Light Grey': 'ffd9d9d9',
  'Green': 'ff00b140',
  'Blue': 'ff0047bb',
  'Transparent': '00000000',
};

/// The scene size for a ratio at a resolution: the short side is the resolution.
(int, int) newProjectSize((int, int) ratio, int resolution) {
  final (a, b) = ratio;
  return a >= b
      ? ((resolution * a / b).round(), resolution)
      : (resolution, (resolution * b / a).round());
}

/// An empty project in the form of AM's own empty export (fixtures 01-empty.xml).
String newProjectXml({
  required String title,
  required int width,
  required int height,
  required int fps,
  required String background,
  DateTime? now,
}) {
  final t = const HtmlEscape(HtmlEscapeMode.attribute).convert(title);
  final modified = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return "<?xml version='1.0' encoding='UTF-8' ?>\n"
      '<scene title="$t" width="$width" height="$height" exportWidth="$width" '
      'exportHeight="$height" precompose="dynamicResolution" bgcolor="#$background" '
      'totalTime="0" fps="$fps" modifiedTime="$modified" ffver="106" '
      'retime="freeze" retimeAdaptFPS="false" />\n';
}

abstract final class _C {
  static const w4 = Color(0xffedeef0);
  static const a2 = Color(0xff1e2239);
  static const p5 = Color(0xff8c8e93);
  // AM's P5 captions reach only 3:1 on W4; this grey reaches WCAG AA.
  static const caption = Color(0xff6b6d76);
}

/// A project's title, size, frame rate and `AARRGGBB` background.
typedef ProjectSettings = ({
  String title,
  int width,
  int height,
  int fps,
  String background,
});

/// AM's New Project sheet (create_project_fragment.xml), or with [current] its Project
/// Settings. Pops with the chosen settings, or null.
/// shortcut: AM's Element type, custom size, precompose and retiming are left out; add them
/// when a project needs them.
class NewProjectSheet extends StatefulWidget {
  const NewProjectSheet({super.key, this.current});

  final ProjectSettings? current;

  @override
  State<NewProjectSheet> createState() => _NewProjectSheetState();
}

class _NewProjectSheetState extends State<NewProjectSheet> {
  late final ProjectSettings? _now = widget.current;
  late final _title = TextEditingController(text: _now?.title ?? 'New Project');

  // Null while a project's own size matches no preset: it is kept until a ratio is picked.
  late (int, int)? _ratio = _now == null
      ? newProjectRatios.first
      : newProjectRatios
            .where((r) => r.$1 * _now.height == r.$2 * _now.width)
            .firstOrNull;
  late var _resolution = _now == null
      ? 1080
      : math.min(_now.width, _now.height);
  late var _fps = _now?.fps ?? 30;
  late var _background = _now == null
      ? 'Black'
      : newProjectBackgrounds.entries
                .where((e) => e.value == _now.background)
                .firstOrNull
                ?.key ??
            '#${_now.background.toUpperCase()}';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Map<String, String> get _backgrounds => {
    ...newProjectBackgrounds,
    if (!newProjectBackgrounds.containsKey(_background))
      _background: _background.substring(1).toLowerCase(),
  };

  (int, int) get _size {
    final r = _ratio, now = _now;
    if (r != null || now == null) return newProjectSize(r!, _resolution);
    // The project's own shape, with the short side at the resolution.
    final short = math.min(now.width, now.height);
    return (
      (now.width * _resolution / short).round(),
      (now.height * _resolution / short).round(),
    );
  }

  void _create() {
    final title = _title.text.trim().isEmpty
        ? 'New Project'
        : _title.text.trim();
    final (w, h) = _size;
    Navigator.of(context).pop((
      title: title,
      width: w,
      height: h,
      fps: _fps,
      background: _backgrounds[_background]!,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final (w, h) = _size;
    const label = TextStyle(fontSize: 15, color: _C.a2);
    Widget row(Widget left, Widget field) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Expanded(child: left),
          SizedBox(width: 180, height: 45, child: field),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(30, 40, 30, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _title,
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(fontSize: 15, color: _C.a2),
                    decoration: InputDecoration(
                      hintText: 'Project title',
                      hintStyle: const TextStyle(color: _C.caption),
                      enabledBorder: const UnderlineInputBorder(
                        borderSide: BorderSide(color: _C.a2),
                      ),
                      focusedBorder: const UnderlineInputBorder(
                        borderSide: BorderSide(color: _C.a2, width: 2),
                      ),
                      suffixIcon: IconButton(
                        tooltip: 'Clear title field',
                        onPressed: _title.clear,
                        icon: const AmIcon('ac_ic_clearfield', width: 20),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 56,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final r in newProjectRatios)
                          _RatioButton(
                            ratio: r,
                            selected: r == _ratio,
                            onTap: () => setState(() => _ratio = r),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  row(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Resolution', style: label),
                        const Text(
                          'Composition Size',
                          style: TextStyle(fontSize: 9, color: _C.caption),
                        ),
                        Text(
                          '$w × $h',
                          style: const TextStyle(
                            fontSize: 9,
                            color: _C.caption,
                          ),
                        ),
                      ],
                    ),
                    _Dropdown<int>(
                      label: 'Resolution',
                      value: _resolution,
                      items: {
                        ...newProjectResolutions,
                        if (!newProjectResolutions.containsKey(_resolution))
                          _resolution: '${_resolution}p',
                      },
                      onSelected: (v) => setState(() => _resolution = v),
                    ),
                  ),
                  row(
                    const Text('Frame Rate', style: label),
                    _Dropdown<int>(
                      label: 'Frame Rate',
                      value: _fps,
                      items: {
                        for (final f in {...newProjectFps, _fps}) f: '$f fps',
                      },
                      onSelected: (v) => setState(() => _fps = v),
                    ),
                  ),
                  row(
                    const Text('Background', style: label),
                    _Dropdown<String>(
                      label: 'Background',
                      value: _background,
                      items: {for (final b in _backgrounds.keys) b: b},
                      swatch: (b) =>
                          Color(int.parse(_backgrounds[b]!, radix: 16)),
                      onSelected: (v) => setState(() => _background = v),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _create,
                      style: TextButton.styleFrom(
                        foregroundColor: _C.a2,
                        minimumSize: const Size(48, 48),
                        textStyle: const TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          fontSize: 17,
                        ),
                      ),
                      child: Text(_now == null ? 'CREATE PROJECT' : 'APPLY'),
                    ),
                  ),
                  const SizedBox(height: 36),
                  Center(
                    child: IconButton(
                      tooltip: 'Cancel',
                      iconSize: 60,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const AmIcon('ic_close_thin'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of AM's ratio presets: a frame of the ratio's shape around its name, Y1 when chosen.
class _RatioButton extends StatelessWidget {
  const _RatioButton({
    required this.ratio,
    required this.selected,
    required this.onTap,
  });

  final (int, int) ratio;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (a, b) = ratio;
    // project_preset_base_dimension: the short side is 31 dp.
    const base = 31.0;
    final w = a >= b ? base * a / b : base;
    final h = a >= b ? base : base * b / a;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Aspect ratio $a:$b',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 48,
          height: 56,
          child: Center(
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: selected ? AmColors.y1 : AmColors.w1,
                border: Border.all(color: _C.a2),
                borderRadius: BorderRadius.circular(2),
              ),
              alignment: Alignment.center,
              child: Text(
                '$a:$b',
                style: const TextStyle(fontSize: 9, color: _C.a2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// AM's white dropdown field (spinner_bg_white) with its dark S9 list.
class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onSelected,
    this.swatch,
  });

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onSelected;
  final Color Function(T)? swatch;

  Widget _swatch(T v) => Container(
    width: 20,
    height: 20,
    margin: const EdgeInsets.only(right: 10),
    decoration: BoxDecoration(
      color: swatch!(v),
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: _C.p5),
    ),
  );

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: label,
    initialValue: value,
    color: AmColors.s9,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final e in items.entries)
        PopupMenuItem(
          value: e.key,
          child: Row(
            children: [
              if (swatch != null) _swatch(e.key),
              Text(e.value, style: const TextStyle(color: AmColors.w1)),
            ],
          ),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AmColors.w1,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (swatch != null) _swatch(value),
          Expanded(
            child: Text(
              items[value]!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: _C.a2),
            ),
          ),
          const AmIcon('ic_dropdown', width: 14),
        ],
      ),
    ),
  );
}

/// Opens the sheet in AM's look: W4 with 20 dp top corners.
/// [taken] are the titles in use; a new project never repeats one (see [newTitle]).
Future<PickedProject?> showNewProjectSheet(
  BuildContext context, {
  Set<String> taken = const {},
}) async {
  final s = await showProjectSettingsSheet(context);
  if (s == null) return null;
  final title = newTitle(s.title, taken);
  final xml = newProjectXml(
    title: title,
    width: s.width,
    height: s.height,
    fps: s.fps,
    background: s.background,
  );
  return PickedProject('$title.xml', utf8.encode(xml));
}

/// [title] when free, else "[title] 1", "[title] 2" and up: the first one not in [taken].
String newTitle(String title, Set<String> taken) {
  if (!taken.contains(title)) return title;
  for (var n = 1; ; n++) {
    if (!taken.contains('$title $n')) return '$title $n';
  }
}

/// The New Project sheet, or AM's Project Settings with [current].
Future<ProjectSettings?> showProjectSettingsSheet(
  BuildContext context, [
  ProjectSettings? current,
]) => showModalBottomSheet<ProjectSettings>(
  context: context,
  isScrollControlled: true,
  backgroundColor: _C.w4,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (_) => NewProjectSheet(current: current),
);
