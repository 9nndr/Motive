// Motive's own settings pages (not in AM): storage, backup, fonts, language, usage, the error
// log, updates and the developer.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'am_color_picker.dart' show AmIntPref, AmPref;
import 'am_fonts.dart' show fontsFolder, importFont;
import 'am_ui.dart';
import 'core/am_render.dart' show backupZip, dedupeMedia;
import 'core/project_source.dart';
import 'core/project_store.dart';

/// The version this build is; a test keeps it equal to pubspec.yaml's.
const appVersion = '0.1.6';

/// Where the app asks whether there is a newer Motive. A small file on the project's own
/// repository rather than the GitHub API, which rate-limits a phone that checks often.
const updateFeed =
    'https://raw.githubusercontent.com/9nndr/motive-arabic/main/version.json';

// ---- Language

final _langPref = AmPref('lang_id', false);

/// Whether the home screen and Motive's own pages are in Indonesian; the editor stays in AM's
/// English.
final appIndonesian = ValueNotifier<bool>(false);

Future<void> loadLanguage() async {
  await _langPref.ready;
  appIndonesian.value = _langPref.value;
}

void setIndonesian(bool on) {
  _langPref.set(on);
  appIndonesian.value = on;
}

/// Switches the language without saving it, for tests.
@visibleForTesting
void setIndonesianForTest(bool on) => appIndonesian.value = on;

/// [en] in the app's language: the Indonesian below, or [en] when it has none.
String tr(String en) => appIndonesian.value ? (_id[en] ?? en) : en;

const _id = <String, String>{};

// ---- Error log

const _logLines = 400;

Future<File> _logFile() async =>
    File('${(await getApplicationSupportDirectory()).path}/errors.log');

/// Adds [what] to the error log with the time; the log keeps its last [_logLines] lines.
Future<void> logError(String what) async {
  try {
    final f = await _logFile();
    final old = f.existsSync() ? await f.readAsLines() : <String>[];
    final lines = [
      ...old,
      '[${DateTime.now().toIso8601String().substring(0, 19)}] $what',
    ];
    await f.writeAsString(
      '${lines.skip((lines.length - _logLines).clamp(0, lines.length)).join('\n')}\n',
    );
  } catch (_) {} // The log must never be the thing that fails.
}

/// Sends uncaught Flutter and Dart errors to the log as well.
void installErrorLog() {
  final shown = FlutterError.onError;
  FlutterError.onError = (d) {
    shown?.call(d);
    logError(
      '${d.exceptionAsString()}\n${d.stack.toString().split('\n').take(8).join('\n')}',
    );
  };
  ui.PlatformDispatcher.instance.onError = (e, s) {
    logError('$e\n${s.toString().split('\n').take(8).join('\n')}');
    return false;
  };
}

// ---- Opening links

const _media = MethodChannel('motive/media');

Future<void> openUrl(String url) async {
  if (Platform.isAndroid || Platform.isIOS) {
    await _media.invokeMethod<void>('openUrl', url);
  } else {
    await Process.run(
      Platform.isMacOS
          ? 'open'
          : Platform.isWindows
          ? 'explorer'
          : 'xdg-open',
      [url],
    );
  }
}

// ---- Sizes

/// The bytes of every file under [d], none when it does not exist.
Future<int> folderBytes(Directory d) async {
  if (!d.existsSync()) return 0;
  var n = 0;
  await for (final e in d.list(recursive: true, followLinks: false)) {
    if (e is File) n += await e.length();
  }
  return n;
}

/// A size in Arabic text: the digits and the unit are Latin, so an isolate keeps them left to
/// right and the number first, instead of the unit jumping in front of it.
String bytesLabel(int b) => b >= 1 << 30
    ? '\u2066${(b / (1 << 30)).toStringAsFixed(2)} GB\u2069'
    : b >= 1 << 20
    ? '\u2066${(b / (1 << 20)).toStringAsFixed(1)} MB\u2069'
    : '\u2066${(b / 1024).toStringAsFixed(0)} KB\u2069';

// ---- Page frame

const _ink = Color(0xff1e2239);
const _card = Color(0xffeaeaec);
const _body = TextStyle(fontSize: 13, color: _ink, height: 1.4);
const _head = TextStyle(fontSize: 15, color: _ink, fontWeight: FontWeight.w700);

/// True while a settings page is shown inside the desk's floating window: the page then draws
/// its content only, with no bar of its own and no phone column.
final deskEmbedded = ValueNotifier<bool>(false);

/// The white page Motive's settings open: a dark bar with Back and the title.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (deskEmbedded.value) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
        children: children,
      );
    }
    return PhoneWidth(
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            Container(
              color: _ink,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 50,
                        child: IconButton(
                          tooltip: 'رجوع',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const AmIcon('ac_ic_back', color: Colors.white),
                        ),
                      ),
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  }
}

Widget _button(String label, VoidCallback? onTap) => Padding(
  padding: const EdgeInsets.only(top: 12),
  child: SizedBox(
    height: 48,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: _ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: _card,
        disabledForegroundColor: const Color(0xff5c5f70),
      ),
      onPressed: onTap,
      child: Text(label),
    ),
  ),
);

Widget _line(String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Row(
    children: [
      Expanded(child: Text(label, style: _body)),
      Text(value, style: _body.copyWith(fontWeight: FontWeight.w700)),
    ],
  ),
);

void _say(BuildContext context, String m) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

// ---- Storage

class StoragePage extends StatefulWidget {
  const StoragePage({super.key, required this.store});
  final DiskProjectStore store;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  List<(String, int)>? _sizes;
  bool _cleaning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final root = widget.store.root;
      var media = 0, versions = 0, rest = 0;
      if (root.existsSync()) {
        for (final p in root.listSync().whereType<Directory>()) {
          for (final e in p.listSync()) {
            final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
            final b = e is File
                ? await e.length()
                : await folderBytes(Directory(e.path));
            if (name == 'media') {
              media += b;
            } else if (name == 'versions') {
              versions += b;
            } else {
              rest += b;
            }
          }
        }
      }
      // Project media are links to one copy each in the pool; files that are not links count too.
      media += await folderBytes(Directory(widget.store.pool));
      final sizes = [
        (tr('ملفات المشروع'), rest),
        (tr('الوسائط'), media),
        (tr('سجل الإصدارات'), versions),
        (
          tr('الخطوط المنزّلة'),
          await folderBytes(await fontsFolder(imported: false)),
        ),
        (
          tr('الخطوط المستوردة'),
          await folderBytes(await fontsFolder(imported: true)),
        ),
        (tr('الكاش'), await folderBytes(await getTemporaryDirectory())),
      ];
      if (mounted) setState(() => _sizes = sizes);
    } catch (e) {
      logError('Storage: $e');
      if (mounted) setState(() => _error = '$e');
    }
  }

  int get _total => (_sizes ?? const []).fold(0, (n, s) => n + s.$2);

  Future<void> _clean() async {
    setState(() => _cleaning = true);
    final before = _total;
    try {
      await dedupeMedia(widget.store.root.path, widget.store.pool);
      await FilePicker.clearTemporaryFiles();
      final cache = await getTemporaryDirectory();
      if (cache.existsSync()) {
        for (final e in cache.listSync()) {
          await e.delete(recursive: true);
        }
      }
      await _measure();
      if (mounted) {
        _say(context, '${bytesLabel((before - _total).clamp(0, before))} ✓');
      }
    } catch (e) {
      logError('Clean up: $e');
      if (mounted) _say(context, '$e');
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizes = _sizes;
    return _Page(
      title: tr('التخزين'),
      children: [
        if (_error != null)
          Text(_error!, style: _body.copyWith(color: Colors.red.shade800))
        else if (sizes == null)
          Text(tr('جارٍ القراءة...'), style: _body)
        else ...[
          for (final (label, b) in sizes) _line(label, bytesLabel(b)),
          const Divider(),
          _line(tr('الإجمالي'), bytesLabel(_total)),
        ],
        const SizedBox(height: 12),
        Text(
          tr(
            'التنظيف يشيل الوسائط غير المستخدمة والكاش. المشاريع تبقى كما هي.',
          ),
          style: _body,
        ),
        _button(
          _cleaning ? tr('جارٍ التنظيف...') : tr('تنظيف'),
          _cleaning || sizes == null ? null : _clean,
        ),
      ],
    );
  }
}

// ---- Backup

/// Writes every project into a ZIP; Android saves it to Download/Motive, iOS and a desk to a
/// picked folder. Returns where it went, or null when the person cancelled.
Future<String?> backUpProjects(DiskProjectStore store) async {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      'Motive-backup-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}.zip';
  final tmp = File('${(await getTemporaryDirectory()).path}/$name');
  await tmp.parent.create(recursive: true);
  try {
    await backupZip(store.root.path, tmp.path, write: true);
    if (Platform.isAndroid || Platform.isIOS) {
      final where = await _media.invokeMethod<String>('saveMedia', {
        'path': tmp.path,
        'name': name,
        'mime': 'application/zip',
      });
      // iOS asks where in Files; null when cancelled there.
      if (Platform.isIOS) return where;
      return 'Download/Motive/$name';
    }
    final dir = await FilePicker.pickDirectory(dialogTitle: 'Save $name to');
    if (dir == null) return null;
    final to = '${dir.toFilePath()}/$name';
    await tmp.copy(to);
    return to;
  } finally {
    if (tmp.existsSync()) await tmp.delete();
  }
}

/// Adds every project in the backup [zip] as a new one, with its media and edit time; the
/// count added.
Future<int> restoreProjects(ProjectStore store, String zip) async {
  final dest = Directory(
    '${(await getTemporaryDirectory()).path}/restore-${DateTime.now().microsecondsSinceEpoch}',
  );
  try {
    await backupZip(zip, dest.path, write: false);
    var n = 0;
    for (final d in dest.listSync().whereType<Directory>()) {
      final xml = File('${d.path}/project.xml');
      if (!xml.existsSync()) continue;
      final media = Directory('${d.path}/media');
      final p = await store.add(
        PickedProject(
          'project.xml',
          await xml.readAsBytes(),
          mediaDir: media.existsSync() ? media.path : null,
        ),
      );
      final time = File('${d.path}/edit_time');
      if (time.existsSync() && p.mediaDir != null) {
        await time.copy('${Directory(p.mediaDir!).parent.path}/edit_time');
      }
      n++;
    }
    if (n == 0) throw 'this file is not a Motive backup';
    // Restored media are plain files; put each content in the pool once, as the app keeps them.
    if (store is DiskProjectStore) {
      await dedupeMedia(store.root.path, store.pool);
    }
    return n;
  } finally {
    if (dest.existsSync()) await dest.delete(recursive: true);
  }
}

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.store, required this.onRestored});
  final DiskProjectStore store;
  final VoidCallback onRestored;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  String? _result;

  Future<void> _run(Future<String?> Function() job) async {
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final r = await job();
      if (mounted && r != null) setState(() => _result = r);
    } catch (e) {
      logError('Backup: $e');
      if (mounted) setState(() => _result = '✗ $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: tr('النسخ الاحتياطي والاستعادة'),
    children: [
      Text(
        tr(
          'النسخة الاحتياطية فيها كل المشاريع مع وسائطها في ملف ZIP واحد. الاستعادة تضيف مشاريع النسخة جانب الموجود، ولا تستبدل شيئاً.',
        ),
        style: _body,
      ),
      _button(
        _busy ? tr('جارٍ العمل...') : tr('نسخ كل المشاريع احتياطياً'),
        _busy
            ? null
            : () => _run(() async {
                final to = await backUpProjects(widget.store);
                return to == null ? null : '✓ $to';
              }),
      ),
      _button(
        _busy ? tr('جارٍ العمل...') : tr('استعادة من نسخة احتياطية'),
        _busy
            ? null
            : () => _run(() async {
                final f = await FilePicker.pickFile();
                final path = f?.xFile.path;
                if (path == null) return null;
                final n = await restoreProjects(widget.store, path);
                widget.onRestored();
                return '✓ $n ${tr('المشاريع').toLowerCase()}';
              }),
      ),
      if (_result case final r?)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SelectableText(r, style: _body),
        ),
    ],
  );
}

// ---- Fonts

class FontsPage extends StatefulWidget {
  const FontsPage({super.key});

  @override
  State<FontsPage> createState() => _FontsPageState();
}

class _FontsPageState extends State<FontsPage> {
  List<File>? _imported, _downloaded;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<List<File>> _list(bool imported) async =>
      (await fontsFolder(imported: imported))
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.part'))
          .toList()
        ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

  Future<void> _read() async {
    final i = await _list(true), d = await _list(false);
    if (mounted) {
      setState(() {
        _imported = i;
        _downloaded = d;
      });
    }
  }

  Future<void> _import() async {
    final picked = await FilePicker.pickFiles();
    for (final f in picked) {
      final n = f.name.toLowerCase();
      if (n.endsWith('.ttf') || n.endsWith('.otf')) {
        await importFont(f.name, f.xFile.openRead());
      } else if (mounted) {
        _say(context, '${f.name}: .ttf / .otf');
      }
    }
    await _read();
  }

  Future<void> _delete(List<File> files) async {
    for (final f in files) {
      if (f.existsSync()) await f.delete();
    }
    await _read();
  }

  Widget _rows(List<File>? files) => files == null
      ? Text(tr('جارٍ القراءة...'), style: _body)
      : files.isEmpty
      ? Text(tr('لا توجد خطوط هنا بعد.'), style: _body)
      : Column(
          children: [
            for (final f in files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(f.uri.pathSegments.last, style: _body),
                subtitle: Text(
                  bytesLabel(f.lengthSync()),
                  style: _body.copyWith(fontSize: 11),
                ),
                trailing: IconButton(
                  tooltip: tr('حذف'),
                  icon: const Icon(Icons.delete_outline, color: _ink),
                  onPressed: () => _delete([f]),
                ),
              ),
          ],
        );

  @override
  Widget build(BuildContext context) => _Page(
    title: tr('الخطوط'),
    children: [
      Text(tr('الخطوط المستوردة'), style: _head),
      _rows(_imported),
      _button(tr('استيراد خط'), _import),
      const SizedBox(height: 28),
      Text(tr('الخطوط المنزّلة'), style: _head),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          tr(
            'الخطوط المنزّلة ترجع لوحدها لما يحتاجها أي مشروع.',
          ),
          style: _body.copyWith(fontSize: 12),
        ),
      ),
      _rows(_downloaded),
      if (_downloaded?.isNotEmpty ?? false)
        _button(tr('حذف كل المنزّل'), () => _delete(_downloaded!)),
    ],
  );
}

// ---- Usage

/// Exports finished, counted by the editor.
final exportCount = AmIntPref('export_count', 0);

/// Counts over every stored project's XML: layers by their tags, effects by id.
({int layers, Map<String, int> effects}) countXml(String xml) {
  final effects = <String, int>{};
  for (final m in RegExp(r'<effect\s[^>]*id="([^"]+)"').allMatches(xml)) {
    final id = m.group(1)!.split('.').last;
    effects[id] = (effects[id] ?? 0) + 1;
  }
  final layers = RegExp(
    r'<(shape|text|embedScene|audio|drawing|nullobj|camera)[\s>]',
  ).allMatches(xml).length;
  return (layers: layers, effects: effects);
}

String durationLabel(int ms) {
  final m = ms ~/ 60000;
  return m >= 60 ? '${m ~/ 60} h ${m % 60} m' : '$m m';
}

class UsageStatsPage extends StatefulWidget {
  const UsageStatsPage({super.key, required this.store});
  final DiskProjectStore store;

  @override
  State<UsageStatsPage> createState() => _UsageStatsPageState();
}

class _UsageStatsPageState extends State<UsageStatsPage> {
  ({int projects, int editMs, int layers, Map<String, int> effects})? _s;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    await exportCount.ready;
    var editMs = 0, layers = 0, projects = 0;
    final effects = <String, int>{};
    for (final p in await widget.store.list()) {
      projects++;
      final dir = Directory(p.mediaDir!).parent.path;
      final t = File('$dir/edit_time');
      if (t.existsSync()) editMs += int.tryParse(await t.readAsString()) ?? 0;
      try {
        final c = countXml(
          utf8.decode(await widget.store.read(p), allowMalformed: true),
        );
        layers += c.layers;
        c.effects.forEach((k, v) => effects[k] = (effects[k] ?? 0) + v);
      } catch (_) {} // A project that cannot be read counts as no layers.
    }
    if (mounted) {
      setState(
        () => _s = (
          projects: projects,
          editMs: editMs,
          layers: layers,
          effects: effects,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final top = s == null
        ? const <MapEntry<String, int>>[]
        : (s.effects.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)));
    return _Page(
      title: tr('إحصاءات الاستخدام'),
      children: s == null
          ? [Text(tr('جارٍ القراءة...'), style: _body)]
          : [
              _line(tr('المشاريع'), '${s.projects}'),
              _line(tr('إجمالي وقت التعديل'), durationLabel(s.editMs)),
              _line(tr('الصادرات'), '${exportCount.value}'),
              _line(tr('الطبقات'), '${s.layers}'),
              const SizedBox(height: 20),
              Text(tr('المؤثرات الأكثر استخداماً'), style: _head),
              if (top.isEmpty) Text(tr('لا مؤثرات بعد.'), style: _body),
              for (final e in top.take(10)) _line(e.key, '${e.value}x'),
            ],
    );
  }
}

// ---- Error log page

class ErrorLogPage extends StatefulWidget {
  const ErrorLogPage({super.key});

  @override
  State<ErrorLogPage> createState() => _ErrorLogPageState();
}

class _ErrorLogPageState extends State<ErrorLogPage> {
  String? _text;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final f = await _logFile();
    final t = f.existsSync() ? await f.readAsString() : '';
    if (mounted) setState(() => _text = t.trim());
  }

  @override
  Widget build(BuildContext context) {
    final t = _text;
    return _Page(
      title: tr('سجل الأخطاء'),
      children: [
        if (t == null)
          Text(tr('جارٍ القراءة...'), style: _body)
        else if (t.isEmpty)
          Text(tr('لا توجد أخطاء مسجلة.'), style: _body)
        else ...[
          _button(tr('نسخ'), () {
            Clipboard.setData(ClipboardData(text: '$appVersion\n$t'));
            _say(context, tr('تم النسخ'));
          }),
          _button(tr('مسح'), () async {
            final f = await _logFile();
            if (f.existsSync()) await f.delete();
            await _read();
          }),
          const SizedBox(height: 16),
          SelectableText(
            t,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: _ink,
            ),
          ),
        ],
      ],
    );
  }
}

// ---- Updates

/// Whether release tag [tag] (v1.2.3) is newer than [mine] (1.2.0).
bool isNewer(String tag, String mine) {
  List<int> parts(String v) => [
    for (final p
        in v.replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[.+-]')).take(3))
      int.tryParse(p) ?? 0,
  ];
  final a = parts(tag), b = parts(mine);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

typedef Release = ({String version, String url, String notes});

/// The newest Motive published in [updateFeed]; null when there is none.
Future<Release?> latestRelease() async {
  final c = HttpClient()..userAgent = 'Motive';
  try {
    final r = await (await c.getUrl(Uri.parse(updateFeed))).close();
    final body = await r.transform(utf8.decoder).join();
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    final j = jsonDecode(body) as Map<String, dynamic>;
    final v = (j['version'] as String?)?.trim() ?? '';
    if (v.isEmpty) throw 'no version in the update file';
    // One feed for both apps: the phone takes `url`, the desk takes `windows_url` when the file
    // names one, so neither is offered the other's download.
    final android = (j['url'] as String?)?.trim() ?? '';
    final windows = (j['windows_url'] as String?)?.trim() ?? '';
    return (
      version: v,
      url: Platform.isWindows && windows.isNotEmpty ? windows : android,
      notes: (j['notes'] as String?)?.trim() ?? '',
    );
  } finally {
    c.close();
  }
}

/// The release to offer at launch: null when this one is the latest or GitHub cannot be asked,
/// such as offline.
Future<Release?> newerRelease() async {
  try {
    final r = await latestRelease();
    return r != null && isNewer(r.version, appVersion) ? r : null;
  } catch (_) {
    return null;
  }
}

class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key});

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  Release? _latest;
  String? _status;
  bool _checking = false;
  bool _offline = false;
  double? _progress;
  String? _installPath;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
      _latest = null;
      _installPath = null;
      _offline = false;
      _progress = null;
    });
    try {
      final r = await latestRelease();
      if (!mounted) return;
      setState(() {
        _latest = r;
        _status = r == null
            ? tr('لا يوجد ملف تحديث بعد.')
            : isNewer(r.version, appVersion)
            ? tr('يوجد إصدار أحدث: ${r.version}')
            : tr('أنت على أحدث إصدار.');
      });
    } on SocketException {
      if (mounted) {
        setState(() {
          _offline = true;
          _status = tr('لا يوجد اتصال بالإنترنت. تحقق من الشبكة ثم أعد المحاولة.');
        });
      }
    } catch (e) {
      logError('Update check: $e');
      if (mounted) {
        setState(() {
          _offline = true;
          _status = tr('تعذّر الوصول إلى ملف التحديث. حاول بعد قليل.');
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// Fetches the APK into the cache, then hands it to Android's installer.
  Future<void> _downloadAndInstall() async {
    final r = _latest;
    if (r == null || r.url.isEmpty) return;
    setState(() {
      _progress = 0;
      _status = tr('جارٍ التنزيل...');
    });
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/downloads');
      await dir.create(recursive: true);
      final file = File('${dir.path}/Motive-${r.version}.apk');
      final c = HttpClient()..userAgent = 'Motive';
      try {
        final res = await (await c.getUrl(Uri.parse(r.url))).close();
        if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
        final total = res.contentLength;
        final sink = file.openWrite();
        var got = 0;
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0 && mounted) {
            setState(() => _progress = got / total);
          }
        }
        await sink.close();
      } finally {
        c.close();
      }
      if (!mounted) return;
      setState(() {
        _progress = null;
        _installPath = file.path;
        _status = tr('تم التنزيل. اضغط تثبيت لإكمال التحديث.');
      });
      await _install(file.path);
    } on SocketException {
      if (mounted) {
        setState(() {
          _progress = null;
          _status = tr('انقطع الاتصال أثناء التنزيل. أعد المحاولة.');
        });
      }
    } catch (e) {
      logError('Update download: $e');
      if (mounted) {
        setState(() {
          _progress = null;
          _status = tr('تعذّر تنزيل التحديث: $e');
        });
      }
    }
  }

  Future<void> _install(String path) async {
    try {
      await _media.invokeMethod<void>('installApk', path);
    } catch (e) {
      logError('Update install: $e');
      if (mounted) {
        setState(() => _status = tr('لم يُفتح المثبّت. التطبيق محفوظ في: $path'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _latest;
    final newer = r != null && isNewer(r.version, appVersion);
    return _Page(
      title: tr('التحقق من التحديثات'),
      children: [
        _line(tr('الإصدار الحالي'), appVersion),
        _line(tr('أحدث إصدار'), _checking ? '...' : r?.version ?? '—'),
        if (r != null && r.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(r.notes, style: _body),
        ],
        const SizedBox(height: 12),
        Text(_checking ? tr('جارٍ التحقق...') : _status ?? '', style: _body),
        if (_progress != null) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: (_progress ?? 0) == 0 ? null : _progress,
          ),
        ],
        if (newer && Platform.isAndroid && _progress == null)
          _button(
            _installPath == null ? tr('تنزيل وتثبيت') : tr('تثبيت'),
            _installPath == null
                ? () => _downloadAndInstall()
                : () => _install(_installPath!),
          ),
        if (newer && !Platform.isAndroid && r.url.isNotEmpty)
          _button(tr('صفحة التنزيل'), () => openUrl(r.url)),
        _button(tr('تحقق مرة أخرى'), _checking ? null : _check),
      ],
    );
  }
}

// ---- Licence

/// Motive's own licence: the app belongs to one person, and a modified or repackaged copy is not
/// allowed. The third-party libraries keep their own licences, which the open-source page lists.
const motiveLicence = '''ترخيص استخدام Motive

هذا التطبيق ملك خاص. كل الحقوق محفوظة لصاحبه: الكود، والتصميم، والترجمة، والاسم، والشعار.

يُسمح لك:
• تثبيت التطبيق واستخدامه لنفسك على أجهزتك.
• إنشاء مشاريعك والاحتفاظ بها ونسخها احتياطياً. مشاريعك التي تصنعها بالتطبيق ملكك وحدك.
• الاحتفاظ بنسخة من التطبيق كما نُزّلت من المصدر الرسمي.

لا يُسمح:
• تعديل التطبيق أو تغيير أي جزء منه، أو بناء نسخة معدّلة منه.
• إعادة توزيعه أو نشره أو بيعه أو تأجيره، أو تضمينه في أي منتج أو خدمة أخرى.
• إزالة هذا الترخيص أو أي إشعار ملكية من التطبيق.
• فكّ التطبيق أو محاولة استخراج كوده المصدري أو تجاوز حماية التوقيع فيه.

حماية النسخة
التطبيق يتحقق من توقيعه ومن ملفاته عند كل تشغيل. النسخة المعدّلة أو الموقّعة بمفتاح آخر لا تعمل: تفتح على شاشة فارغة ولا تفتح أي مشروع.

التحديثات
تُنزَّل التحديثات من مصدرها الرسمي داخل التطبيق فقط. أي نسخة من مصدر آخر غير موثوقة وقد تكون معدّلة.

المكتبات
التطبيق مبني على مكتبات مفتوحة المصدر (Flutter ومكتبات Rust وغيرها)، ولكل منها ترخيصه الخاص. هذا الترخيص لا يغيّر تراخيصها.

إخلاء المسؤولية
التطبيق يُقدَّم كما هو، دون أي ضمان. المخالفة لهذا الترخيص تُنهي حقك في استخدام التطبيق.''';

class LicencePage extends StatelessWidget {
  const LicencePage({super.key});

  @override
  Widget build(BuildContext context) => _Page(
    title: tr('الترخيص'),
    children: [
      SelectableText(
        motiveLicence,
        style: _body.copyWith(height: 1.7),
      ),
      const SizedBox(height: 18),
      _button(tr('نسخ الترخيص'), () async {
        await Clipboard.setData(const ClipboardData(text: motiveLicence));
        if (context.mounted) _say(context, tr('تم النسخ'));
      }),
    ],
  );
}
