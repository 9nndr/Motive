import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'am_ui.dart';
import 'core/am_core.dart';
import 'core/am_render.dart';
import 'core/project_source.dart';
import 'core/project_store.dart';
import 'am_home.dart';
import 'editor_page.dart';

export 'am_home.dart'
    show
        ProjectsPage,
        Inspector,
        Thumbnailer,
        sizeLabel,
        duplicateTitle,
        retitle,
        setSceneAttr,
        longDate;

void main() {
  runApp(
    MotiveApp(
      source: FilePickerSource(),
      inspector: inspectInBackground,
      store: DiskProjectStore.open(),
      thumbnailer: renderThumbnail,
    ),
  );
}

/// The card picture at AM's thumbnail time (SceneKt.getThumbTime): a third of the latest end
/// among the top-level layers that draw, small enough for a project card.
Future<ui.Image> renderThumbnail(Uint8List bytes, String? mediaDir) async {
  final layers = inspectBytes(bytes).layers;
  final end = [
    for (final l in layers)
      if (l.groupDepth == 0 && l.kind != 'audio')
        int.tryParse(l.endTime ?? '') ?? 0,
  ].fold(0, math.max);
  final v = await Viewer.open(
    bytes,
    await extractAmAssets(),
    mediaDir: mediaDir,
  );
  try {
    // The card shows it at 80 dp, which is 240 px on a 3x screen.
    final k = 240 / math.max(v.width, v.height);
    final frame = await v.render(
      end ~/ 3,
      w: math.max(1, (v.width * k).round()),
      h: math.max(1, (v.height * k).round()),
    );
    return frame.toImage();
  } finally {
    v.close();
  }
}

class MotiveApp extends StatelessWidget {
  const MotiveApp({
    super.key,
    required this.source,
    required this.inspector,
    required this.store,
    this.opener = openEditor,
    this.thumbnailer,
  });

  final ProjectSource source;
  final Inspector inspector;
  final Future<ProjectStore> store;
  final EditorOpener opener;

  /// Draws project card thumbnails; without one the cards show a plain square.
  final Thumbnailer? thumbnailer;

  @override
  Widget build(BuildContext context) {
    // The editor is AM's dark edit screen; its dialogs and sheets follow this theme.
    return MaterialApp(
      title: 'Motive',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: AmColors.accent,
          onPrimary: AmColors.a11,
          surface: AmColors.a9,
          onSurface: AmColors.w1,
        ),
        scaffoldBackgroundColor: AmColors.a10,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: AmSlidePageTransitionsBuilder(),
            TargetPlatform.iOS: AmSlidePageTransitionsBuilder(),
            TargetPlatform.macOS: AmSlidePageTransitionsBuilder(),
            TargetPlatform.windows: AmSlidePageTransitionsBuilder(),
            TargetPlatform.linux: AmSlidePageTransitionsBuilder(),
          },
        ),
      ),
      home: ProjectsPage(
        source: source,
        inspector: inspector,
        store: store,
        opener: opener,
        thumbnailer: thumbnailer,
      ),
    );
  }
}
