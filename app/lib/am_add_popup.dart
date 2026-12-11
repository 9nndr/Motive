// AM's add-layer popup (activity_edit_addpopup.xml) with its Shape tab, whose thumbnails are
// drawn the way gLa/hLr.java draws them.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';

enum AmAddTab { shape, media, audio, object }

/// The 251 dp sheet over the bottom of the screen (re/notes/playbar-addpopup-spec.md 3).
// shortcut: the Template tab (AM's online feed), Element / Project and the two drawing tools
// are not built; the drawing buttons stay dimmed until Edit Drawing and Edit Points exist.
class AmAddPopup extends StatefulWidget {
  const AmAddPopup({
    super.key,
    required this.shapes,
    required this.onShape,
    required this.onText,
    required this.onMedia,
    required this.onSound,
    required this.onClose,
    required this.onCamera,
    required this.onNull,
    required this.onEmptyGroup,
  });

  /// Null while the list loads.
  final List<MenuShape>? shapes;
  final ValueChanged<MenuShape> onShape;
  final VoidCallback onText, onMedia, onSound;
  final VoidCallback onClose, onCamera, onNull, onEmptyGroup;

  @override
  State<AmAddPopup> createState() => _AmAddPopupState();
}

class _AmAddPopupState extends State<AmAddPopup> {
  // The popup always opens on Shape (EA:6146).
  var _tab = AmAddTab.shape;
  final _pages = PageController();
  var _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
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
      onTap: () => setState(() => _tab = t),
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
        height: 251,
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
                        AmAddTab.media => _viewAll(97, widget.onMedia),
                        AmAddTab.audio => _viewAll(75, widget.onSound),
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
                  Expanded(
                    child: _item('ic_add_freehanddrawing', 'Freehand Drawing'),
                  ),
                  Expanded(
                    child: _item('ic_add_vectordrawing', 'Vector Drawing'),
                  ),
                  SizedBox(
                    height: 58,
                    child: _item('ic_add_text', 'Text', onTap: widget.onText),
                  ),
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

  /// The mini browser's View All tile (minibrowser_listbutton_viewall): Motive has no recent
  /// list yet, so it opens the picker straight away.
  Widget _viewAll(double size, VoidCallback onTap) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(left: 8.5),
      child: SizedBox.square(
        dimension: size,
        child: Padding(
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
        final per = cols * 3;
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
                            for (var r = 0; r < 3; r++)
                              SizedBox(
                                height: 61,
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: _cell(list, p * per + c * 3 + r),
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
