// AM's add-layer popup (activity_edit_addpopup.xml) with its Shape tab, whose thumbnails are
// drawn the way gLa/hLr.java draws them.
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';
import 'media_import.dart';

enum AmAddTab { shape, media, audio, object }

/// The 251 dp sheet over the bottom of the screen (re/notes/playbar-addpopup-spec.md 3).
// shortcut: the Template tab (AM's online feed) and Element / Project are not built.
class AmAddPopup extends StatefulWidget {
  const AmAddPopup({
    super.key,
    this.height = 251,
    required this.shapes,
    required this.onShape,
    required this.onText,
    required this.onMedia,
    required this.onSound,
    required this.onClose,
    required this.onCamera,
    required this.onNull,
    required this.onEmptyGroup,
    required this.onVector,
    required this.onFreehand,
    this.onDeviceMedia,
    this.listMedia = listDeviceMedia,
  });

  /// 251 dp over a phone's timeline; a desk's inspector gives its whole height.
  final double height;

  /// A photo, video or sound picked from the mini browser, added at once.
  final void Function(DeviceMedia media, bool audio)? onDeviceMedia;
  final Future<List<DeviceMedia>> Function({required bool audio}) listMedia;

  /// Null while the list loads.
  final List<MenuShape>? shapes;
  final ValueChanged<MenuShape> onShape;

  /// Vector Drawing: a new path layer, straight into Edit Points.
  final VoidCallback onVector;
  final VoidCallback onFreehand;
  final VoidCallback onText, onMedia, onSound;
  final VoidCallback onClose, onCamera, onNull, onEmptyGroup;

  @override
  State<AmAddPopup> createState() => _AmAddPopupState();
}

class _AmAddPopupState extends State<AmAddPopup> {
  /// In a desk's inspector, taller than the phone's 251 dp.
  bool get _tall => widget.height > 251;

  // The popup always opens on Shape (EA:6146).
  var _tab = AmAddTab.shape;
  final _pages = PageController();
  var _page = 0;

  // The mini browsers' lists, read once each time the popup opens (null while loading), why
  // they failed, the thumbnails read so far, and the sound being previewed.
  final _lists = <bool, List<DeviceMedia>?>{};
  final _failed = <bool, String?>{};
  final _thumbs = <String, Future<Uint8List?>>{};
  String? _playing;

  @override
  void dispose() {
    _pages.dispose();
    if (_playing != null) previewDeviceAudio(null);
    super.dispose();
  }

  void _load(bool audio) {
    // A failed list waits for Allow Access instead of asking again on every build.
    if (_lists.containsKey(audio) || _failed[audio] != null) return;
    _lists[audio] = null;
    _failed[audio] = null;
    widget
        .listMedia(audio: audio)
        .then(
          (l) => mounted ? setState(() => _lists[audio] = l) : null,
          onError: (Object e) => mounted
              ? setState(() {
                  _lists.remove(audio);
                  _failed[audio] = '$e';
                })
              : null,
        );
  }

  Future<Uint8List?> _thumb(String uri) =>
      _thumbs[uri] ??= deviceThumb(uri).catchError((Object _) => null);

  void _preview(String uri) {
    final again = _playing == uri;
    setState(() => _playing = again ? null : uri);
    previewDeviceAudio(again ? null : uri);
  }

  static String _clock(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// Loading, refused access (with AM's Allow Access) and empty states of a mini browser.
  Widget? _state(bool audio, String empty) {
    _load(audio);
    if (_failed[audio] case final why?) {
      final denied = why.contains('Security') || why.contains('ermission');
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                denied
                    ? 'Allow access to your photos, videos and music to add them here.'
                    : 'Could not list your media: $why',
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AmColors.w1),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => setState(() {
                _failed.remove(audio);
                _load(audio);
              }),
              style: TextButton.styleFrom(
                backgroundColor: AmColors.s8,
                foregroundColor: AmColors.w1,
                minimumSize: const Size(0, 38),
              ),
              child: Text(denied ? 'Allow Access' : 'Try Again'),
            ),
          ],
        ),
      );
    }
    if (_lists[audio] == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2, color: AmColors.y1),
        ),
      );
    }
    return null;
  }

  /// gLa/kU0: two rows that scroll sideways, View All first, then 97 dp tiles.
  Widget _mediaList() {
    final waiting = _state(false, '');
    if (waiting != null) return waiting;
    final list = _lists[false]!;
    return Stack(
      children: [
        GridView.builder(
          // A desk's tall inspector scrolls 110 dp tiles down instead of two rows sideways.
          scrollDirection: _tall ? Axis.vertical : Axis.horizontal,
          gridDelegate: _tall
              ? const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 110,
                )
              : const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                ),
          itemCount: list.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) return _viewAllTile(widget.onMedia);
            final m = list[i - 1];
            final video = m.mime.startsWith('video/');
            return Tooltip(
              message: 'Add ${m.name}',
              child: GestureDetector(
                onTap: () => widget.onDeviceMedia?.call(m, false),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: AmColors.s8),
                    FutureBuilder(
                      future: _thumb(m.uri),
                      builder: (context, s) => s.data == null
                          ? const SizedBox()
                          : Image.memory(s.data!, fit: BoxFit.cover),
                    ),
                    const ColoredBox(color: Color(0x11000000)),
                    if (video) ...[
                      const Center(child: AmIcon('ac_ic_play')),
                      Positioned(
                        right: 3,
                        bottom: 2,
                        child: Text(
                          _clock(m.ms),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AmColors.w1,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
        if (list.isEmpty)
          Align(
            // Under the View All tile, not over it.
            alignment: _tall ? const Alignment(0, -0.5) : Alignment.center,
            child: const Text(
              'No photos or videos were found',
              style: TextStyle(fontSize: 15, color: AmColors.w1),
            ),
          ),
      ],
    );
  }

  /// gLa/V4u: one row of 75 dp cards, View All first. A tap plays a preview; the bar at the
  /// bottom adds the sound.
  Widget _audioList() {
    final waiting = _state(true, '');
    if (waiting != null) return waiting;
    final list = _lists[true]!;
    if (_tall) {
      return GridView.builder(
        padding: const EdgeInsets.all(8.5),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 80,
        ),
        itemCount: list.length + 1,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.all(2.5),
          child: i == 0
              ? _viewAllTile(widget.onSound)
              : _audioCard(list[i - 1]),
        ),
      );
    }
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(left: 8.5),
      itemCount: list.length + 1,
      itemBuilder: (context, i) => Center(
        child: SizedBox.square(
          dimension: 80,
          child: Padding(
            padding: const EdgeInsets.all(2.5),
            child: i == 0
                ? _viewAllTile(widget.onSound)
                : _audioCard(list[i - 1]),
          ),
        ),
      ),
    );
  }

  Widget _audioCard(DeviceMedia m) {
    final playing = _playing == m.uri;
    return GestureDetector(
      onTap: () => _preview(m.uri),
      child: Container(
        decoration: BoxDecoration(
          color: AmColors.s8,
          borderRadius: BorderRadius.circular(2),
          border: playing ? Border.all(color: AmColors.y1, width: 2) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder(
              future: _thumb(m.uri),
              builder: (context, s) => s.data == null
                  ? const SizedBox()
                  : Image.memory(s.data!, fit: BoxFit.cover),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AmColors.w1),
                  ),
                  Text(
                    _clock(m.ms),
                    style: const TextStyle(fontSize: 9, color: AmColors.w1),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 26,
              child: Tooltip(
                message: 'Add ${m.name}',
                child: InkWell(
                  onTap: () {
                    if (_playing != null) previewDeviceAudio(null);
                    widget.onDeviceMedia?.call(m, true);
                  },
                  child: const ColoredBox(
                    color: Color(0x32000000),
                    child: Center(
                      child: AmIcon(
                        'ac_ic_add_element',
                        width: 16,
                        height: 16,
                        color: AmColors.w1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    String icon,
    String label, {
    bool active = false,
    VoidCallback? onTap,
  }) {
    final color = active ? AmColors.y1 : AmColors.w1;
    final body = Opacity(
      opacity: onTap != null ? 1 : 0.35,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: AmIcon(icon, color: color),
          ),
          SizedBox(
            height: 23,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: 9,
                height: 1.1,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? body
        : Tooltip(
            message: label,
            child: InkResponse(onTap: onTap, child: body),
          );
  }

  Widget _tabButton(AmAddTab t, String icon, String label) => Expanded(
    child: _item(
      icon,
      label,
      active: _tab == t,
      onTap: () {
        if (_playing != null && t != AmAddTab.audio) {
          previewDeviceAudio(null);
          _playing = null;
        }
        setState(() => _tab = t);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      color: AmColors.a9w5p,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(13.5)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: widget.height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 58,
                    child: Row(
                      children: [
                        const SizedBox(width: 6),
                        _tabButton(AmAddTab.shape, 'ic_add_object', 'Shape'),
                        _tabButton(
                          AmAddTab.media,
                          'ic_add_imagevideo',
                          'Media',
                        ),
                        _tabButton(AmAddTab.audio, 'ic_add_audio', 'Audio'),
                        _tabButton(
                          AmAddTab.object,
                          'ic_add_object_element',
                          'Object / Element',
                        ),
                        Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(vertical: 5),
                          color: AmColors.a11,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: AmColors.a9,
                      child: switch (_tab) {
                        AmAddTab.shape => _shapePages(),
                        AmAddTab.media => _mediaList(),
                        AmAddTab.audio => _audioList(),
                        AmAddTab.object => _objects(),
                      },
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 58,
              child: Column(
                children: [
                  // A desk's tall popup keeps the phone's spacing, at the top.
                  for (final (icon, label, onTap) in [
                    (
                      'ic_add_freehanddrawing',
                      'Freehand Drawing',
                      widget.onFreehand,
                    ),
                    ('ic_add_vectordrawing', 'Vector Drawing', widget.onVector),
                  ])
                    if (_tall)
                      SizedBox(
                        height: 72,
                        child: _item(icon, label, onTap: onTap),
                      )
                    else
                      Expanded(child: _item(icon, label, onTap: onTap)),
                  SizedBox(
                    height: 58,
                    child: _item('ic_add_text', 'Text', onTap: widget.onText),
                  ),
                  if (_tall) const Spacer(),
                  SizedBox(
                    height: 50,
                    child: Tooltip(
                      message: 'Close',
                      child: InkResponse(
                        onTap: widget.onClose,
                        child: const Center(
                          child: AmIcon('ic_button_close_add'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The mini browser's View All tile (minibrowser_listbutton_viewall): the full picker.
  Widget _viewAllTile(VoidCallback onTap) => Padding(
    padding: const EdgeInsets.all(6),
    child: Material(
      color: AmColors.s8,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AmIcon('ac_media_addpopup_view_all'),
            SizedBox(height: 4),
            Text(
              'View All',
              style: TextStyle(fontSize: 12, color: AmColors.w1),
            ),
          ],
        ),
      ),
    ),
  );

  /// The Object / Element tab: AM's 2 x 2 grid, 64 dp items 10 dp apart, 16 dp from the top.
  Widget _objects() {
    Widget obj(String icon, String label, VoidCallback onTap, double h) =>
        Padding(
          padding: const EdgeInsets.all(10),
          child: SizedBox(
            width: 64,
            height: h,
            child: Tooltip(
              message: label,
              child: InkResponse(
                onTap: onTap,
                child: Column(
                  children: [
                    SizedBox(height: 32, child: Center(child: AmIcon(icon))),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 10, color: AmColors.w1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                obj('ic_camera_outline', 'Camera', widget.onCamera, 71),
                obj('ic_null', 'Null', widget.onNull, 71),
              ],
            ),
            obj('ic_empty_group', 'Empty Group', widget.onEmptyGroup, 64),
          ],
        ),
      ),
    );
  }

  /// EA.sIE: pages of 3 rows of 48 dp cells, as many columns as fit (at least 4), filled
  /// column by column, with AM's page dots under them.
  Widget _shapePages() {
    final list = widget.shapes;
    if (list == null) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2, color: AmColors.y1),
        ),
      );
    }
    if (list.isEmpty) {
      return const Center(
        child: Text('No shapes found', style: TextStyle(color: AmColors.w1)),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth - 18;
        final cols = (w / 48).floor().clamp(4, 99);
        final gap = (w - 48 * cols) / cols;
        // Three rows on a phone; as many as fit in a taller desk inspector.
        final rows = ((box.maxHeight - 10) / 61).floor().clamp(3, 99);
        final per = cols * rows;
        final pages = (list.length / per).ceil();
        return Stack(
          children: [
            PageView.builder(
              controller: _pages,
              itemCount: pages,
              onPageChanged: (p) => setState(() => _page = p),
              itemBuilder: (context, p) => Padding(
                padding: const EdgeInsets.fromLTRB(9, 5, 9, 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var c = 0; c < cols; c++)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap / 2),
                        child: Column(
                          children: [
                            for (var r = 0; r < rows; r++)
                              SizedBox(
                                height: 61,
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  // Down the columns page by page on a phone; across
                                  // the rows in a desk's tall grid.
                                  child: _cell(
                                    list,
                                    p * per +
                                        (_tall ? r * cols + c : c * rows + r),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 3,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < pages; i++)
                    Container(
                      width: 4,
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _page
                            ? AmColors.w1
                            : const Color(0x7fffffff),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _cell(List<MenuShape> list, int i) {
    if (i >= list.length) return const SizedBox(width: 48, height: 48);
    final s = list[i];
    return SizedBox.square(
      dimension: 48,
      child: Tooltip(
        message: 'Add ${s.id}',
        child: InkResponse(
          onTap: () => widget.onShape(s),
          child: Center(
            child: SizedBox(
              width: 40,
              height: 40,
              child: CustomPaint(painter: _ShapeThumb(s)),
            ),
          ),
        ),
      ),
    );
  }
}

/// A shape's outline fit in 300 of 340 units: closed shapes filled white at alpha 178, open
/// ones as a 40-unit white line with a 4-unit black core.
class _ShapeThumb extends CustomPainter {
  _ShapeThumb(this.shape);
  final MenuShape shape;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _parse(shape.path);
    final b = path.getBounds();
    if (b.isEmpty && b.width == 0 && b.height == 0) return;
    final fit = 300 / (b.width > b.height ? b.width : b.height);
    canvas.scale(size.width / 340);
    canvas.translate(170, 170);
    canvas.scale(fit);
    canvas.translate(-b.center.dx, -b.center.dy);
    Paint paint(Color c, PaintingStyle s, double w) => Paint()
      ..color = c
      ..style = s
      ..strokeWidth = w / fit
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (shape.closed) {
      canvas.drawPath(
        path,
        paint(const Color(0xb2ffffff), PaintingStyle.fill, 40),
      );
    } else {
      canvas.drawPath(
        path,
        paint(const Color(0xb2ffffff), PaintingStyle.stroke, 40),
      );
      canvas.drawPath(
        path,
        paint(const Color(0xb2000000), PaintingStyle.stroke, 4),
      );
    }
  }

  @override
  bool shouldRepaint(_ShapeThumb old) => old.shape != shape;
}

/// Reads the M, L, C and Z path data `am_viewer_shapes` writes.
ui.Path _parse(String d) {
  final p = ui.Path();
  final tokens = RegExp(
    r'[MLCZ]|-?[\d.]+(?:e-?\d+)?',
  ).allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      case 'C':
        p.cubicTo(n(), n(), n(), n(), n(), n());
      case 'Z':
        p.close();
    }
  }
  return p;
}
