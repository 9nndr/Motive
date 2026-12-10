// Picking an image, video or sound for the add menu, and reading its size and length.
import 'dart:io';
import 'dart:ui' as ui;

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
