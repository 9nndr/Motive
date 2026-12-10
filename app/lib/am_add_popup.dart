// AM's add-layer popup (activity_edit_addpopup.xml) with its Shape tab, whose thumbnails are
// drawn the way gLa/hLr.java draws them.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'am_ui.dart';
import 'core/am_render.dart';

/// The 251 dp sheet over the bottom of the screen.
class AmAddPopup extends StatelessWidget {
  const AmAddPopup({
    super.key,
    required this.shapes,
    required this.onShape,
    required this.onText,
    required this.onMedia,
    required this.onSound,
    required this.onClose,
  });

  /// Null while the list loads.
  final List<MenuShape>? shapes;
  final ValueChanged<MenuShape> onShape;
  final VoidCallback onText, onMedia, onSound;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    Widget item(
      String icon,
      String label, {
      bool active = false,
      VoidCallback? onTap,
    }) {
      final color = active ? AmColors.y1 : AmColors.w1;
      // shortcut: Media, Audio, Object, Template and the drawing tabs have no import or op yet.
      final body = Opacity(
        opacity: active || onTap != null ? 1 : 0.35,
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
                        Expanded(
                          child: item('ic_add_object', 'Shape', active: true),
                        ),
                        Expanded(
                          child: item(
                            'ic_add_imagevideo',
                            'Media',
                            onTap: onMedia,
                          ),
                        ),
                        Expanded(
                          child: item('ic_add_audio', 'Audio', onTap: onSound),
                        ),
                        Expanded(
                          child: item(
                            'ic_add_object_element',
                            'Object / Element',
                          ),
                        ),
                        Expanded(child: item('ic_add_templates', 'Template')),
                        Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(vertical: 5),
                          color: AmColors.a11,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(color: AmColors.a9, child: _shapeGrid()),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 58,
              child: Column(
                children: [
                  Expanded(
                    child: item('ic_add_freehanddrawing', 'Freehand Drawing'),
                  ),
                  Expanded(
                    child: item('ic_add_vectordrawing', 'Vector Drawing'),
                  ),
                  SizedBox(
                    height: 58,
                    child: item('ic_add_text', 'Text', onTap: onText),
                  ),
                  SizedBox(
                    height: 50,
                    child: Tooltip(
                      message: 'Close',
                      child: InkResponse(
                        onTap: onClose,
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

  // Three rows of 48 dp cells that page sideways, as AM's ViewPager of grids does.
  Widget _shapeGrid() {
    final list = shapes;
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
    return GridView.count(
      scrollDirection: Axis.horizontal,
      crossAxisCount: 3,
      padding: const EdgeInsets.fromLTRB(9, 5, 9, 5),
      children: [
        for (final s in list)
          Tooltip(
            message: 'Add ${s.id}',
            child: InkResponse(
              onTap: () => onShape(s),
              child: Center(
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: CustomPaint(painter: _ShapeThumb(s)),
                ),
              ),
            ),
          ),
      ],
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
