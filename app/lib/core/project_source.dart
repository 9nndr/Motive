// Platform file access stays behind this interface (AGENTS.md rule 8).
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'am_render.dart';

/// Same limit as am_core's parser (core/src/lib.rs MAX_BYTES), checked before reading.
const maxProjectBytes = 20 * 1024 * 1024;

class PickedProject {
  PickedProject(this.name, this.bytes, {this.mediaDir});
  final String name;

  /// The project XML.
  final Uint8List bytes;

  /// The folder a package's media were unpacked to; null for a plain XML export.
  final String? mediaDir;
}

class ProjectTooLarge implements Exception {
  ProjectTooLarge(this.bytes);
  final int bytes;
  @override
  String toString() => 'File is $bytes bytes; the limit is $maxProjectBytes.';
}

abstract interface class ProjectSource {
  /// Let the user choose a project file and read it. Null if they cancel.
  /// The source file is only read, never written.
  Future<PickedProject?> pick();
}

/// System document picker: Storage Access Framework on Android, document picker on iOS.
class FilePickerSource implements ProjectSource {
  @override
  Future<PickedProject?> pick() async {
    // Any type: exports shared through chat apps do not always carry an XML MIME type.
    // The parser rejects files that are not XML.
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    if (file.name.toLowerCase().endsWith('.amproj')) return _unpack(file);
    final length = await file.length();
    if (length != null && length > maxProjectBytes) {
      throw ProjectTooLarge(length);
    }
    return PickedProject(file.name, await file.readAsBytes());
  }

  /// A project package carries its media, so it is not held to [maxProjectBytes]; its XML is.
  /// Only the latest package stays unpacked.
  Future<PickedProject> _unpack(PlatformFile file) async {
    final root = Directory('${(await getTemporaryDirectory()).path}/packages');
    if (root.existsSync()) await root.delete(recursive: true);
    final dir = Directory(
      '${root.path}/${DateTime.now().millisecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    final copy = File('${dir.path}/package.amproj');
    final sink = copy.openWrite();
    await sink.addStream(file.readAsByteStream());
    await sink.close();
    final media = '${dir.path}/media';
    final xml = await unpackPackage(copy.path, media);
    await copy.delete();
    return PickedProject(file.name, xml, mediaDir: media);
  }
}

/// Asks where to store [bytes] with the system save dialog; false if the user cancels.
/// A new file is always created, so the opened project is never overwritten.
Future<bool> saveProject(String name, Uint8List bytes) async =>
    await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      mimeType: 'text/xml',
    ) !=
    null;
