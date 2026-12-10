import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'am_ui.dart';
import 'core/am_core.dart';
import 'core/am_render.dart';
import 'core/project_source.dart';
import 'core/project_store.dart';
import 'editor_page.dart';
import 'new_project.dart';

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

typedef Inspector = Future<Inspection> Function(Uint8List bytes);
typedef Thumbnailer =
    Future<ui.Image> Function(Uint8List bytes, String? mediaDir);

/// The project's first frame, small enough for a project card.
Future<ui.Image> renderThumbnail(Uint8List bytes, String? mediaDir) async {
  final v = await Viewer.open(
    bytes,
    await extractAmAssets(),
    mediaDir: mediaDir,
  );
  try {
    // The card shows it at 80 dp, which is 240 px on a 3x screen.
    final k = 240 / math.max(v.width, v.height);
    final frame = await v.render(
      0,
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

/// AM's project list, sampled from its Projects tab (AM 5.0.273 on a 3x phone).
abstract final class _Home {
  static const background = Color(0xfff6f6f6);
  static const card = Color(0xffffffff);
  static const ink = Color(0xff1f2238);
  static const uploadButton = Color(0xffd8dcff);
  static const detailIcon = Color(0xff8d8d8d);
  // AM writes the details in #bbbbbb, under 2:1 on white; this grey reaches WCAG AA.
  static const detailText = Color(0xff6b6d76);
  static const error = Color(0xffc62828);

  static final theme = ThemeData(
    brightness: Brightness.light,
    fontFamily: 'SpaceGrotesk',
    scaffoldBackgroundColor: background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ink,
      primary: ink,
      surface: background,
      onSurface: ink,
    ),
  );
}

/// A stored project as the list shows it.
class _Entry {
  _Entry(this.project);
  final StoredProject project;
  Uint8List bytes = Uint8List(0);

  /// Null while it is read, or when it cannot be read ([error] says why).
  Inspection? inspection;
  String? error;
  ui.Image? thumbnail;
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({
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
  final Thumbnailer? thumbnailer;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  /// Null until the stored projects are listed.
  List<_Entry>? _entries;
  String? _busy, _failure;

  // Saves run one after another, so an older one never lands last.
  Future<void> _writes = Future.value();

  @override
  void initState() {
    super.initState();
    _list();
  }

  @override
  void dispose() {
    for (final e in _entries ?? const <_Entry>[]) {
      e.thumbnail?.dispose();
    }
    super.dispose();
  }

  Future<void> _list() async {
    try {
      final all = await (await widget.store).list();
      final entries = [for (final p in all) _Entry(p)];
      if (!mounted) return;
      setState(() => _entries = entries);
      for (final e in entries) {
        await _read(e);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _entries = [];
          _failure = 'Could not list your projects: $e';
        });
      }
    }
  }

  /// Reads [e]'s file again and redraws its card.
  Future<void> _read(_Entry e) async {
    try {
      e.bytes = await (await widget.store).read(e.project);
      e.inspection = await widget.inspector(e.bytes);
      e.error = null;
    } catch (err) {
      e.inspection = null;
      e.error = 'Cannot read this project: $err';
    }
    if (!mounted) return;
    setState(() {});
    await _thumb(e);
  }

  Future<void> _thumb(_Entry e) async {
    final draw = widget.thumbnailer;
    if (draw == null || e.inspection == null) return;
    try {
      final image = await draw(e.bytes, e.project.mediaDir);
      if (!mounted) return image.dispose();
      setState(() {
        e.thumbnail?.dispose();
        e.thumbnail = image;
      });
    } catch (_) {} // A thumbnail that fails to draw leaves the plain square.
  }

  Future<void> _open() => _import(widget.source.pick);

  /// AM's New Project: an empty project, opened in the editor at once as AM does.
  Future<void> _create() async {
    final e = await _import(() => showNewProjectSheet(context));
    if (e != null && mounted) await _edit(e);
  }

  /// Keeps the project [pick] gives as a new stored project; null if cancelled or unreadable.
  Future<_Entry?> _import(Future<PickedProject?> Function() pick) async {
    try {
      final picked = await pick();
      if (picked == null) return null; // Cancelled: keep what was shown.
      setState(() {
        _busy = 'Reading ${picked.name}…';
        _failure = null;
      });
      final inspection = await widget.inspector(picked.bytes);
      final project = await (await widget.store).add(picked);
      final e = _Entry(project)
        ..bytes = picked.bytes
        ..inspection = inspection;
      if (!mounted) return null;
      setState(() {
        _busy = null;
        _entries = [e, ...?_entries];
      });
      _thumb(e);
      return e;
    } on InspectFailure catch (e) {
      _fail('Not a readable Alight Motion XML export: $e');
    } on ProjectTooLarge catch (e) {
      _fail(e.toString());
    } catch (e) {
      _fail('Could not open the file: $e');
    }
    return null;
  }

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _busy = null;
        _failure = message;
      });
    }
  }

  Future<void> _edit(_Entry e) async {
    final store = await widget.store;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditorPage(
          name: '${_title(e)}.xml',
          bytes: e.bytes,
          mediaDir: e.project.mediaDir,
          opener: widget.opener,
          onChanged: (xml) =>
              _writes = _writes.then((_) => store.write(e.project, xml)),
        ),
      ),
    );
    await _writes.catchError(
      (Object err) => _fail('Could not keep edits: $err'),
    );
    if (!mounted) return;
    // The edited project goes to the top, as the list is by last change.
    setState(() => _entries = [e, ...?_entries?.where((x) => x != e)]);
    await _read(e);
  }

  Future<void> _delete(_Entry e) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${_title(e)}?'),
        content: const Text('The project is removed from this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete', style: TextStyle(color: _Home.error)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await (await widget.store).delete(e.project);
      if (!mounted) return;
      setState(() {
        _entries = _entries?.where((x) => x != e).toList();
        e.thumbnail?.dispose();
      });
    } catch (err) {
      _fail('Could not delete: $err');
    }
  }

  static String _title(_Entry e) => e.inspection?.scene.title ?? 'Untitled';

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Theme(
        data: _Home.theme,
        child: Scaffold(
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: FloatingActionButton(
            tooltip: 'New project',
            onPressed: _create,
            backgroundColor: AmColors.y1,
            foregroundColor: _Home.ink,
            shape: const CircleBorder(),
            child: const Icon(Icons.add, size: 36),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                const SizedBox(
                  height: 50,
                  child: Center(
                    child: Text(
                      'Motive',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: _Home.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                _UploadCard(onUpload: _open),
                const SizedBox(height: 28),
                const Text(
                  'Your projects',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: _Home.ink,
                  ),
                ),
                const SizedBox(height: 16),
                if (_busy != null)
                  _Card(
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: _BodyText(_busy!)),
                      ],
                    ),
                  ),
                if (_failure != null) _ErrorCard(_failure!),
                if (_busy != null || _failure != null)
                  const SizedBox(height: 12),
                if (entries == null)
                  const Center(child: CircularProgressIndicator())
                else if (entries.isEmpty && _busy == null)
                  const _EmptyProjects()
                else
                  for (final e in entries) ...[
                    if (e.error != null)
                      _ErrorCard(e.error!, onDelete: () => _delete(e))
                    else if (e.inspection case final i?) ...[
                      _ProjectCard(
                        name: 'project.xml',
                        size: e.bytes.length,
                        scene: i.scene,
                        thumbnail: e.thumbnail,
                        onTap: () => _edit(e),
                        onDelete: () => _delete(e),
                      ),
                      if (i.unknownElements.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                          child: _BodyText(
                            'Not recognized yet, kept as they are: '
                            '${i.unknownElements.entries.map((u) => '${u.key} ×${u.value}').join(', ')}',
                          ),
                        ),
                    ] else
                      const _Card(child: LinearProgressIndicator()),
                    const SizedBox(height: 12),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard(this.message, {this.onDelete});

  final String message;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => _Card(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, color: _Home.error),
        const SizedBox(width: 12),
        Expanded(child: _BodyText(message)),
        if (onDelete != null)
          IconButton(
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, color: _Home.ink),
          ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _Home.card,
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

class _BodyText extends StatelessWidget {
  const _BodyText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 15, color: _Home.ink, height: 1.3),
  );
}

class _UploadCard extends StatelessWidget {
  const _UploadCard({required this.onUpload});

  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 93,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: _Home.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const AmIcon('ic_xml_upload', width: 64, height: 64),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Upload XML file',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: _Home.ink,
              ),
            ),
          ),
          TextButton(
            onPressed: onUpload,
            style: TextButton.styleFrom(
              backgroundColor: _Home.uploadButton,
              foregroundColor: _Home.ink,
              shape: const StadiumBorder(),
              minimumSize: const Size(92, 48),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              textStyle: const TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Upload'),
          ),
        ],
      ),
    );
  }
}

class _EmptyProjects extends StatelessWidget {
  const _EmptyProjects();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        children: [
          Text(
            'No project open yet. Tap + to start a new one, or upload an '
            'XML file exported from Alight Motion (Export > XML). Motive '
            'only reads it, never changes it.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: _Home.detailText,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.name,
    required this.size,
    required this.scene,
    required this.thumbnail,
    required this.onTap,
    required this.onDelete,
  });

  final String name;
  final int size;
  final SceneInfo scene;
  final ui.Image? thumbnail;
  final VoidCallback onTap, onDelete;

  /// AM's file size label: 876b, 10.6KB, 2.3MB.
  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '${bytes}b';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  /// hh:mm:ss, as the duration badge on AM's thumbnails.
  static String durationLabel(int ms) {
    final s = ms ~/ 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(s ~/ 3600)}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final w = int.tryParse(scene.width ?? '');
    final h = int.tryParse(scene.height ?? '');
    final ms = int.tryParse(scene.totalTime ?? '');
    final known = w != null && h != null && w > 0 && h > 0;
    final g = known ? _gcd(w, h) : 1;
    final title = scene.title ?? name.replaceAll(RegExp(r'\.xml$'), '');
    // AM's ⋯ sits on the card, outside the card's own Edit button.
    return Stack(
      children: [
        Semantics(
          button: true,
          label: 'Edit $title',
          excludeSemantics: true,
          child: Material(
            color: _Home.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 80,
                        height: 80,
                        color: Colors.black,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumbnail != null)
                              RawImage(image: thumbnail, fit: BoxFit.contain),
                            if (ms != null)
                              Positioned(
                                left: 6,
                                bottom: 5,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _Home.ink,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    durationLabel(ms),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: _Home.ink,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _Detail(
                                'ic_project_list_ratio',
                                known ? '${w ~/ g}:${h ~/ g}' : '?',
                              ),
                              _Detail(
                                'ic_project_list_res',
                                known ? '${math.min(w, h)}p' : '?',
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              _Detail('ic_project_list_size', sizeLabel(size)),
                              _Detail(
                                'ic_project_list_fps',
                                '${scene.fps ?? '?'}fps',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 4,
          top: 0,
          bottom: 0,
          child: Center(
            child: PopupMenuButton<void>(
              tooltip: 'More',
              icon: const Icon(Icons.more_horiz, color: _Home.ink),
              itemBuilder: (_) => [
                PopupMenuItem(onTap: onDelete, child: const Text('Delete')),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);
}

class _Detail extends StatelessWidget {
  const _Detail(this.icon, this.text);

  final String icon, text;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 85,
      child: Row(
        children: [
          AmIcon(icon, color: _Home.detailIcon),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, color: _Home.detailText),
            ),
          ),
        ],
      ),
    );
  }
}
