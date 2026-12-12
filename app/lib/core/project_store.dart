// The user's projects on the phone, as AM keeps them: one folder each under the app's documents.
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'am_render.dart' show dedupeMedia, linkMedia;
import 'project_source.dart';

/// One stored project.
class StoredProject {
  StoredProject(this.id, {this.mediaDir, DateTime? modified})
    : modified = modified ?? DateTime.now();

  final String id;

  /// When the project file was last written; AM sorts and dates the list by it.
  final DateTime modified;

  /// The package's media, unpacked; null for a project without any.
  final String? mediaDir;

  @override
  bool operator ==(Object other) => other is StoredProject && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

abstract interface class ProjectStore {
  /// Every stored project, the last changed first.
  Future<List<StoredProject>> list();

  /// Keeps a picked or new project as a new one; a package's media move in with it.
  Future<StoredProject> add(PickedProject picked);

  Future<Uint8List> read(StoredProject p);

  /// Replaces the project's XML.
  Future<void> write(StoredProject p, Uint8List bytes);

  Future<void> delete(StoredProject p);

  /// A new project holding [xml] and a copy of [p]'s media, as AM's Duplicate.
  Future<StoredProject> duplicate(StoredProject p, Uint8List xml);

  /// The card picture kept for the project as a PNG; null once the project has changed.
  Future<Uint8List?> thumbnail(StoredProject p);

  Future<void> keepThumbnail(StoredProject p, Uint8List png);
}

/// Projects as folders: `project.xml`, and `media/` when it came from a package.
class DiskProjectStore implements ProjectStore {
  DiskProjectStore(this.root);

  final Directory root;

  /// Where media files live once, linked from the projects' `media/` folders.
  String get pool => '${root.parent.path}/media_pool';

  /// Also pools the media of older projects, copied before they were linked, and drops pooled
  /// files no project uses; in the background, as it reads every new file once.
  static Future<ProjectStore> open() async {
    final store = DiskProjectStore(
      Directory('${(await getApplicationDocumentsDirectory()).path}/projects'),
    );
    if (store.root.existsSync()) {
      dedupeMedia(store.root.path, store.pool).ignore();
    }
    return store;
  }

  Directory _dir(StoredProject p) => Directory('${root.path}/${p.id}');
  File _xml(String id) => File('${root.path}/$id/project.xml');
  File _thumb(String id) => File('${root.path}/$id/card.png');

  // The folder may not exist yet: it is made when media is first added.
  StoredProject _project(String id) => StoredProject(
    id,
    mediaDir: '${root.path}/$id/media',
    modified: _xml(id).existsSync() ? _xml(id).lastModifiedSync() : null,
  );

  @override
  Future<List<StoredProject>> list() async {
    if (!root.existsSync()) return [];
    final ids = [
      for (final d in root.listSync().whereType<Directory>())
        d.path.split(Platform.pathSeparator).last,
    ].where((id) => _xml(id).existsSync()).toList();
    final all = [for (final id in ids) _project(id)];
    all.sort((a, b) => b.modified.compareTo(a.modified));
    return all;
  }

  Future<String> _newId() async {
    var n = DateTime.now().microsecondsSinceEpoch;
    while (Directory('${root.path}/$n').existsSync()) {
      n++;
    }
    await Directory('${root.path}/$n').create(recursive: true);
    return '$n';
  }

  @override
  Future<StoredProject> add(PickedProject picked) async {
    final id = await _newId();
    final media = picked.mediaDir;
    if (media != null && Directory(media).existsSync()) {
      await _move(Directory(media), Directory('${root.path}/$id/media'));
    }
    await _xml(id).writeAsBytes(picked.bytes, flush: true);
    return _project(id);
  }

  @override
  Future<Uint8List> read(StoredProject p) => _xml(p.id).readAsBytes();

  /// A crash midway leaves the old file whole.
  @override
  Future<void> write(StoredProject p, Uint8List bytes) async {
    final tmp = File('${_xml(p.id).path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_xml(p.id).path);
    // The kept picture shows the old project.
    if (_thumb(p.id).existsSync()) await _thumb(p.id).delete();
  }

  @override
  Future<Uint8List?> thumbnail(StoredProject p) async =>
      _thumb(p.id).existsSync() ? _thumb(p.id).readAsBytes() : null;

  @override
  Future<void> keepThumbnail(StoredProject p, Uint8List png) =>
      _thumb(p.id).writeAsBytes(png, flush: true);

  @override
  Future<void> delete(StoredProject p) => _dir(p).delete(recursive: true);

  @override
  Future<StoredProject> duplicate(StoredProject p, Uint8List xml) async {
    final id = await _newId();
    final media = Directory(p.mediaDir!);
    if (media.existsSync()) {
      await for (final e in media.list(recursive: true)) {
        final rel = e.path.substring(media.path.length);
        if (e is File) {
          await linkMedia(e.path, '${root.path}/$id/media$rel', pool);
        }
      }
    }
    await _xml(id).writeAsBytes(xml, flush: true);
    return _project(id);
  }

  /// Rename when both sit on one file system, as cache and documents do on a phone; else copy.
  static Future<void> _move(Directory from, Directory to) async {
    try {
      await from.rename(to.path);
    } on FileSystemException {
      await for (final e in from.list(recursive: true)) {
        final rel = e.path.substring(from.path.length);
        if (e is Directory) {
          await Directory('${to.path}$rel').create(recursive: true);
        } else if (e is File) {
          await File('${to.path}$rel').parent.create(recursive: true);
          await e.copy('${to.path}$rel');
        }
      }
      await from.delete(recursive: true);
    }
  }
}
