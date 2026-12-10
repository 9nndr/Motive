// The user's projects on the phone, as AM keeps them: one folder each under the app's documents.
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'project_source.dart';

/// One stored project.
class StoredProject {
  StoredProject(this.id, {this.mediaDir});

  final String id;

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
}

/// Projects as folders: `project.xml`, and `media/` when it came from a package.
class DiskProjectStore implements ProjectStore {
  DiskProjectStore(this.root);

  final Directory root;

  static Future<ProjectStore> open() async => DiskProjectStore(
    Directory('${(await getApplicationDocumentsDirectory()).path}/projects'),
  );

  Directory _dir(StoredProject p) => Directory('${root.path}/${p.id}');
  File _xml(String id) => File('${root.path}/$id/project.xml');

  StoredProject _project(String id) {
    final media = Directory('${root.path}/$id/media');
    return StoredProject(id, mediaDir: media.existsSync() ? media.path : null);
  }

  @override
  Future<List<StoredProject>> list() async {
    if (!root.existsSync()) return [];
    final ids = [
      for (final d in root.listSync().whereType<Directory>())
        d.path.split(Platform.pathSeparator).last,
    ].where((id) => _xml(id).existsSync()).toList();
    final modified = {for (final id in ids) id: _xml(id).lastModifiedSync()};
    ids.sort((a, b) => modified[b]!.compareTo(modified[a]!));
    return [for (final id in ids) _project(id)];
  }

  @override
  Future<StoredProject> add(PickedProject picked) async {
    var n = DateTime.now().microsecondsSinceEpoch;
    while (Directory('${root.path}/$n').existsSync()) {
      n++;
    }
    final id = '$n';
    await Directory('${root.path}/$id').create(recursive: true);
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
  }

  @override
  Future<void> delete(StoredProject p) => _dir(p).delete(recursive: true);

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
