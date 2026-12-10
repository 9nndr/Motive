import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'am_ui.dart';
import 'new_project.dart';

/// What the Export & Share page asks for: a video at a resolution, the XML, or the current frame.
sealed class ExportChoice {}

class ExportVideo extends ExportChoice {
  ExportVideo(this.short);

  /// The shorter side in px, as AM's resolution names it (1080 for 1080p).
  final int short;
}

class ExportXml extends ExportChoice {}

class ExportFrame extends ExportChoice {}

/// AM's Export & Share page (export_list_popup_frag, export_item). Pops with an [ExportChoice].
class ExportPage extends StatefulWidget {
  const ExportPage({
    super.key,
    required this.canVideo,
    required this.sceneShort,
    required this.fps,
    required this.videoEstimate,
    required this.xmlBytes,
    this.freeSpace,
  });

  /// Video export and saving frames to the gallery run on Android only for now.
  final bool canVideo;

  /// The scene's shorter side; the video resolution starts at the largest that fits it.
  final int sceneShort;
  final num fps;

  /// The MP4's size in bytes at a resolution.
  final int Function(int short) videoEstimate;
  final int xmlBytes;

  /// Free bytes on the phone; null where it is not known.
  final int? freeSpace;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

abstract final class _C {
  static const ht = Color(0xff1e2239);
  static const w4 = Color(0xffedeef0);
  static const g3 = Color(0xffd8d8d8);
  // AM's notes use G3 #d8d8d8, under 2:1 on white; this grey reaches WCAG AA.
  static const note = Color(0xff6b6d76);
}

/// AM's size label: 876b, 10.6KB, 2.3MB, 45.8GB.
String sizeLabel(int bytes) {
  const k = 1024;
  if (bytes < k) return '${bytes}b';
  if (bytes < k * k) return '${(bytes / k).toStringAsFixed(1)}KB';
  if (bytes < k * k * k) return '${(bytes / (k * k)).toStringAsFixed(1)}MB';
  return '${(bytes / (k * k * k)).toStringAsFixed(1)}GB';
}

enum _Kind { video, xml, frame }

class _ExportPageState extends State<ExportPage> {
  late var _kind = widget.canVideo ? _Kind.video : _Kind.xml;
  late var _short = newProjectResolutions.keys.firstWhere(
    (r) => r <= widget.sceneShort,
    orElse: () => newProjectResolutions.keys.last,
  );

  String get _estimate => switch (_kind) {
    _Kind.video => sizeLabel(widget.videoEstimate(_short)),
    _Kind.xml => sizeLabel(widget.xmlBytes),
    // A PNG's size depends on what the frame shows.
    _Kind.frame => '–',
  };

  ExportChoice get _choice => switch (_kind) {
    _Kind.video => ExportVideo(_short),
    _Kind.xml => ExportXml(),
    _Kind.frame => ExportFrame(),
  };

  @override
  Widget build(BuildContext context) {
    final fps = widget.fps % 1 == 0 ? widget.fps.toInt() : widget.fps;
    final free = widget.freeSpace;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Theme(
        data: ThemeData(
          brightness: Brightness.light,
          fontFamily: 'SpaceGrotesk',
          colorScheme: ColorScheme.fromSeed(seedColor: _C.ht, primary: _C.ht),
        ),
        child: Scaffold(
          backgroundColor: _C.w4,
          body: SafeArea(
            child: Column(
              children: [
                Container(
                  height: 49,
                  color: AmColors.w1,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: 'Cancel',
                          onPressed: () => Navigator.pop(context),
                          icon: const AmIcon('ac_ic_cancel', color: _C.ht),
                        ),
                      ),
                      const Text(
                        'Export & Share',
                        style: TextStyle(fontSize: 17, color: _C.ht),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 0.7, thickness: 0.7, color: _C.g3),
                Container(
                  color: AmColors.w1,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: Column(
                    children: [
                      if (free != null)
                        _Estimate('Available Space', sizeLabel(free)),
                      _Estimate('File size (estimate)', _estimate),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(10),
                    children: [
                      _Option(
                        icon: 'ic_export_video',
                        title: 'Video',
                        note: widget.canVideo
                            ? 'MP4 ${newProjectResolutions[_short]} ${fps}fps'
                            : 'Needs Android for now',
                        selected: _kind == _Kind.video,
                        onTap: widget.canVideo
                            ? () => setState(() => _kind = _Kind.video)
                            : null,
                        below: _kind == _Kind.video
                            ? _ResolutionDropdown(
                                value: _short,
                                onSelected: (r) => setState(() => _short = r),
                              )
                            : null,
                      ),
                      _Option(
                        icon: 'ic_export_xml',
                        title: 'XML',
                        note: 'Opens in Alight Motion',
                        selected: _kind == _Kind.xml,
                        onTap: () => setState(() => _kind = _Kind.xml),
                      ),
                      _Option(
                        icon: 'ic_export_currentframe',
                        title: 'Current Frame as PNG',
                        note: widget.canVideo
                            ? 'Saved to Pictures/Motive'
                            : 'Needs Android for now',
                        selected: _kind == _Kind.frame,
                        onTap: widget.canVideo
                            ? () => setState(() => _kind = _Kind.frame)
                            : null,
                      ),
                      // shortcut: packages, image sequences and GIFs have no writer yet; AM's
                      // Upload to Cloud and template export are left out, as Motive has no cloud.
                      for (final (icon, title) in const [
                        ('ic_export_package', 'Project Package'),
                        ('ic_export_imagesequence', 'Image Sequence'),
                        ('ic_export_gif', 'GIF'),
                      ])
                        _Option(
                          icon: icon,
                          title: title,
                          note: 'Not available yet',
                          selected: false,
                          onTap: null,
                        ),
                    ],
                  ),
                ),
                Container(
                  color: AmColors.w1,
                  padding: const EdgeInsets.fromLTRB(15, 12, 15, 15),
                  child: SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () => Navigator.pop(context, _choice),
                      style: TextButton.styleFrom(
                        backgroundColor: _C.ht,
                        foregroundColor: AmColors.y1,
                        padding: const EdgeInsets.all(12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          fontSize: 20,
                        ),
                      ),
                      child: const Text('Export'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of AM's estimate rows: a 17 sp label with its value on the right.
class _Estimate extends StatelessWidget {
  const _Estimate(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 17, color: _C.ht),
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 17, color: _C.ht)),
      ],
    ),
  );
}

/// The resolution dropdown AM shows under the chosen Video item (quickOptionsHolder).
class _ResolutionDropdown extends StatelessWidget {
  const _ResolutionDropdown({required this.value, required this.onSelected});

  final int value;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'Export Resolution',
    initialValue: value,
    color: AmColors.s9,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final e in newProjectResolutions.entries)
        PopupMenuItem(
          value: e.key,
          child: Text(e.value, style: const TextStyle(color: AmColors.w1)),
        ),
    ],
    child: SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15),
        child: Row(
          children: [
            Expanded(
              child: Text(
                newProjectResolutions[value]!,
                style: const TextStyle(fontSize: 15, color: _C.ht),
              ),
            ),
            const AmIcon('ic_dropdown', width: 14),
          ],
        ),
      ),
    ),
  );
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
    this.below,
  });

  final String icon, title, note;
  final bool selected;
  final VoidCallback? onTap;

  /// Shown under the item, past a W4 line, as AM's quick options are.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Material(
        color: AmColors.w1,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Semantics(
              inMutuallyExclusiveGroup: true,
              checked: selected,
              enabled: enabled,
              child: Opacity(
                opacity: enabled ? 1 : 0.5,
                child: InkWell(
                  onTap: onTap,
                  child: SizedBox(
                    height: 70,
                    child: Row(
                      children: [
                        // purchase_option_radio: a ring, or Y1 inside a thick HT ring when chosen.
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected ? AmColors.y1 : null,
                              border: Border.all(
                                color: _C.ht,
                                width: selected ? 4.5 : 1.5,
                              ),
                            ),
                          ),
                        ),
                        AmIcon(icon, width: 22, height: 22, color: _C.ht),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: _C.ht,
                                ),
                              ),
                              Text(
                                note,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: _C.note,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (below != null) ...[
              const Divider(height: 2, thickness: 2, color: _C.w4),
              below!,
            ],
          ],
        ),
      ),
    );
  }
}
