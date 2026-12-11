// Picking an image, video or sound for the add menu, and reading its size and length.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';

/// Lets the user pick an image or video, or a sound when [sound]; null if they cancel.
typedef MediaPicker =
    Future<({String name, Stream<List<int>> data})?> Function(bool sound);

Future<({String name, Stream<List<int>> data})?> pickMedia(bool sound) async {
  final f = await FilePicker.pickFile(
    type: sound ? FileType.audio : FileType.media,
  );
  return f == null ? null : (name: f.name, data: f.xFile.openRead());
}

/// The MIME type AM lists for a file name, or null for one it cannot use.
String? mediaMime(String name) => switch (name.split('.').last.toLowerCase()) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'webp' => 'image/webp',
  'gif' => 'image/gif',
  'bmp' => 'image/bmp',
  'mp4' || 'm4v' => 'video/mp4',
  'mov' => 'video/quicktime',
  'webm' => 'video/webm',
  'mkv' => 'video/x-matroska',
  '3gp' => 'video/3gpp',
  'mp3' => 'audio/mpeg',
  'm4a' || 'aac' => 'audio/mp4',
  'wav' => 'audio/wav',
  'ogg' || 'opus' => 'audio/ogg',
  'flac' => 'audio/flac',
  _ => null,
};

/// An image's size, or a video's size and length, or a sound's length (size 0).
Future<({int width, int height, int? ms})> probeMedia(
  String path,
  String mime,
) async {
  if (mime.startsWith('image/')) {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final d = await ui.ImageDescriptor.encoded(buffer);
    final size = (width: d.width, height: d.height, ms: null);
    d.dispose();
    buffer.dispose();
    return size;
  }
  final p = VideoPlayerController.file(File(path));
  try {
    await p.initialize();
    final v = p.value;
    return (
      width: v.size.width.round(),
      height: v.size.height.round(),
      ms: v.duration.inMilliseconds,
    );
  } finally {
    await p.dispose();
  }
}

/// A photo, video or sound in the phone's MediaStore, for the add popup's mini browser.
typedef DeviceMedia = ({
  String uri,
  String name,
  String mime,
  int width,
  int height,
  int ms,
});

const _channel = MethodChannel('motive/media');

/// The phone's photos and videos, or sounds when [audio], newest first (gLa/kU0). Empty off
/// Android; throws when media access is refused.
Future<List<DeviceMedia>> listDeviceMedia({required bool audio}) async {
  if (!Platform.isAndroid) return const [];
  final list = await _channel.invokeListMethod<Map<Object?, Object?>>(
    'listMedia',
    {'audio': audio},
  );
  return [
    for (final m in list ?? const <Map<Object?, Object?>>[])
      (
        uri: m['uri']! as String,
        name: m['name']! as String,
        mime: m['mime'] as String? ?? '',
        width: m['width'] as int? ?? 0,
        height: m['height'] as int? ?? 0,
        ms: (m['duration'] as int?) ?? 0,
      ),
  ];
}

/// A JPEG thumbnail of [uri] about [size] px, or null when the phone gives none.
Future<Uint8List?> deviceThumb(String uri, {int size = 240}) =>
    Platform.isAndroid
    ? _channel.invokeMethod<Uint8List>('thumb', {'uri': uri, 'size': size})
    : Future.value();

/// [m] copied out of the MediaStore into a temporary file, as a picked file.
Future<({String name, Stream<List<int>> data})> openDeviceMedia(
  DeviceMedia m,
) async {
  final dir = await Directory.systemTemp.createTemp('pick');
  final file = File('${dir.path}/${m.name.replaceAll('/', '_')}');
  await _channel.invokeMethod<void>('copyUri', {
    'uri': m.uri,
    'path': file.path,
  });
  return (name: m.name, data: file.openRead());
}

/// Plays [uri] as the audio tab's preview, replacing any; null stops it.
Future<void> previewDeviceAudio(String? uri) async {
  if (Platform.isAndroid) {
    await _channel.invokeMethod<bool>('previewAudio', {'uri': uri});
  }
}
