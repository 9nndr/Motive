// Dart side of the am_render C ABI (render/src/ffi.rs): opens a project and renders frames.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:path_provider/path_provider.dart';

DynamicLibrary _open() {
  if (Platform.isAndroid) return DynamicLibrary.open('libam_render.so');
  if (Platform.isIOS) return DynamicLibrary.process();
  final override = Platform.environment['AM_RENDER_LIB'];
  if (override != null) return DynamicLibrary.open(override);
  if (Platform.isMacOS) {
    return DynamicLibrary.open('../render/target/release/libam_render.dylib');
  }
  throw UnsupportedError(
    'am_render is not built for ${Platform.operatingSystem}',
  );
}

final _lib = _open();
final _openViewer = _lib
    .lookupFunction<
      Pointer<Utf8> Function(
        Pointer<Uint8>,
        Size,
        Pointer<Utf8>,
        Pointer<Utf8>,
        Pointer<Pointer<Void>>,
      ),
      Pointer<Utf8> Function(
        Pointer<Uint8>,
        int,
        Pointer<Utf8>,
        Pointer<Utf8>,
        Pointer<Pointer<Void>>,
      )
    >('am_viewer_open');
final _render = _lib
    .lookupFunction<
      Pointer<Utf8> Function(Pointer<Void>, Int64, Pointer<Uint8>, Size),
      Pointer<Utf8> Function(Pointer<Void>, int, Pointer<Uint8>, int)
    >('am_viewer_render');
final _close = _lib
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'am_viewer_close',
    );
final _free = _lib
    .lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
      'am_render_string_free',
    );

class RenderFailure implements Exception {
  RenderFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

Map<String, dynamic> _take(Pointer<Utf8> p) {
  if (p == nullptr) throw RenderFailure('internal error: no result');
  try {
    final json = jsonDecode(p.toDartString()) as Map<String, dynamic>;
    if (json['ok'] != true) {
      throw RenderFailure(json['error'] as String? ?? 'unknown error');
    }
    return json;
  } finally {
    _free(p);
  }
}

class Frame {
  Frame(this.rgba, this.width, this.height, this.skipped);

  /// Straight-alpha RGBA, rows from the top.
  final Uint8List rgba;
  final int width, height;

  /// What the renderer left out of this frame.
  final List<String> skipped;
}

/// An opened project. Calls must not overlap: wait for each [render] before the next call.
class Viewer {
  Viewer._(this._address, this.width, this.height, this.durationMs, this.fphs);

  // The native pointer as an int, so it can cross into background isolates.
  final int _address;
  final int width, height, durationMs, fphs;

  /// Opens an XML export on a background isolate. [assetsDir] holds AM's `effects/` and `shapes/`.
  static Future<Viewer> open(Uint8List bytes, String assetsDir) =>
      Isolate.run(() {
        final buf = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
        final dir = assetsDir.toNativeUtf8();
        final out = malloc<Pointer<Void>>();
        try {
          buf.asTypedList(bytes.length).setAll(0, bytes);
          final j = _take(_openViewer(buf, bytes.length, dir, nullptr, out));
          return Viewer._(
            out.value.address,
            j['width'] as int,
            j['height'] as int,
            j['duration_ms'] as int,
            j['fphs'] as int,
          );
        } finally {
          malloc.free(buf);
          malloc.free(dir);
          malloc.free(out);
        }
      });

  /// Renders the frame at [ms] on a background isolate.
  Future<Frame> render(int ms) {
    final (address, w, h) = (_address, width, height);
    return Isolate.run(() {
      final len = w * h * 4;
      final buf = malloc<Uint8>(len);
      try {
        final j = _take(_render(Pointer.fromAddress(address), ms, buf, len));
        return Frame(
          Uint8List.fromList(buf.asTypedList(len)),
          w,
          h,
          List<String>.from(j['skipped'] as List),
        );
      } finally {
        malloc.free(buf);
      }
    });
  }

  void close() => _close(Pointer.fromAddress(_address));
}

/// Copies the bundled AM effect and shape XML to a folder the renderer can read, once per set
/// of files, and returns that folder.
Future<String> extractAmAssets() async {
  const prefix = 'assets/am/';
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/am_assets');
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final keys = manifest
      .listAssets()
      .where((k) => k.startsWith(prefix))
      .toList();
  if (keys.isEmpty) {
    throw RenderFailure(
      'The app was built without Alight Motion assets '
      '(run tools/build_android_core.sh).',
    );
  }
  final marker = File('${dir.path}/.count');
  if (marker.existsSync() && marker.readAsStringSync() == '${keys.length}') {
    return dir.path;
  }
  for (final key in keys) {
    final data = await rootBundle.load(key);
    final file = File('${dir.path}/${key.substring(prefix.length)}');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
  }
  await marker.writeAsString('${keys.length}');
  return dir.path;
}
