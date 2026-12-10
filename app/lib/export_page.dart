import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'am_ui.dart';

/// AM's Export & Share page (export_list_popup_frag, export_item): pops with 'video' or 'xml'.
class ExportPage extends StatefulWidget {
  const ExportPage({super.key, required this.canVideo});

  /// Video export runs on Android only for now.
  final bool canVideo;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

abstract final class _C {
  static const ht = Color(0xff1e2239);
  static const w4 = Color(0xffedeef0);
  // AM's notes use G3 #d8d8d8, under 2:1 on white; this grey reaches WCAG AA.
  static const note = Color(0xff6b6d76);
}

class _ExportPageState extends State<ExportPage> {
  late String _choice = widget.canVideo ? 'video' : 'xml';

  @override
  Widget build(BuildContext context) {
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
                const Divider(
                  height: 0.7,
                  thickness: 0.7,
                  color: Color(0xffd8d8d8),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(10),
                    children: [
                      _Option(
                        icon: 'ic_export_video',
                        title: 'Video',
                        note: widget.canVideo
                            ? 'MP4 1080p, saved to Movies/Motive'
                            : 'Needs Android for now',
                        selected: _choice == 'video',
                        onTap: widget.canVideo
                            ? () => setState(() => _choice = 'video')
                            : null,
                      ),
                      _Option(
                        icon: 'ic_export_xml',
                        title: 'XML',
                        note: 'Opens in Alight Motion',
                        selected: _choice == 'xml',
                        onTap: () => setState(() => _choice = 'xml'),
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

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
  });

  final String icon, title, note;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Material(
            color: AmColors.w1,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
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
      ),
    );
  }
}
