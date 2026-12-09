import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'core/am_render.dart';

/// Opens a project for preview: the default extracts the bundled AM assets and opens a [Viewer].
typedef PreviewOpener = Future<Viewer> Function(Uint8List bytes);

Future<Viewer> openPreview(Uint8List bytes) async =>
    Viewer.open(bytes, await extractAmAssets());

/// One frame at a time: a time slider, frame steps and the list of what was not drawn.
class PreviewPage extends StatefulWidget {
  const PreviewPage({
    super.key,
    required this.name,
    required this.bytes,
    required this.opener,
  });

  final String name;
  final Uint8List bytes;
  final PreviewOpener opener;

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  Viewer? _viewer;
  String? _error;
  ui.Image? _image;
  List<String> _skipped = const [];
  int _ms = 0;

  // The time asked for while a render runs; rendered when it finishes.
  int? _pending;
  bool _rendering = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    widget
        .opener(widget.bytes)
        .then(
          (v) {
            if (_disposed) {
              v.close();
              return;
            }
            setState(() => _viewer = v);
            _show(0);
          },
          onError: (Object e) {
            if (!_disposed) setState(() => _error = 'Could not open: $e');
          },
        );
  }

  @override
  void dispose() {
    _disposed = true;
    // A render still running owns the viewer; it closes it when done.
    if (!_rendering) _viewer?.close();
    _image?.dispose();
    super.dispose();
  }

  int get _frameMs {
    final fphs = _viewer?.fphs ?? 3000;
    return fphs > 0 ? (100000 / fphs).round() : 33;
  }

  void _show(int ms) {
    setState(() => _ms = ms);
    if (_rendering) {
      _pending = ms;
      return;
    }
    _renderLoop(ms);
  }

  Future<void> _renderLoop(int ms) async {
    final viewer = _viewer!;
    _rendering = true;
    int? next = ms;
    while (next != null) {
      _pending = null;
      try {
        final frame = await viewer.render(next);
        if (_disposed) break;
        final image = await _toImage(frame);
        if (_disposed) {
          image.dispose();
          break;
        }
        setState(() {
          _image?.dispose();
          _image = image;
          _skipped = frame.skipped;
          _error = null;
        });
      } catch (e) {
        if (_disposed) break;
        setState(() => _error = 'Could not render: $e');
      }
      next = _pending;
    }
    _rendering = false;
    if (_disposed) viewer.close();
  }

  static Future<ui.Image> _toImage(Frame f) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      f.rgba,
      f.width,
      f.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  Widget build(BuildContext context) {
    final viewer = _viewer;
    return Scaffold(
      appBar: AppBar(title: Text('Preview · ${widget.name}')),
      body: SafeArea(
        child: viewer == null
            ? Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center),
                      )
                    : const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text('Preparing the renderer…'),
                        ],
                      ),
              )
            : _player(context, viewer),
      ),
    );
  }

  Widget _player(BuildContext context, Viewer v) {
    final text = Theme.of(context).textTheme;
    final end = v.durationMs > 0 ? v.durationMs - 1 : 0;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: v.width / v.height,
              child: _image == null
                  ? const Center(child: CircularProgressIndicator())
                  : RawImage(image: _image, fit: BoxFit.contain),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous frame',
                onPressed: _ms > 0
                    ? () => _show((_ms - _frameMs).clamp(0, end))
                    : null,
                icon: const Icon(Icons.skip_previous),
              ),
              Expanded(
                child: Slider(
                  value: _ms.clamp(0, end).toDouble(),
                  max: end.toDouble(),
                  label: '$_ms ms',
                  onChanged: end > 0 ? (x) => _show(x.round()) : null,
                ),
              ),
              IconButton(
                tooltip: 'Next frame',
                onPressed: _ms < end
                    ? () => _show((_ms + _frameMs).clamp(0, end))
                    : null,
                icon: const Icon(Icons.skip_next),
              ),
            ],
          ),
        ),
        Text(
          '${(_ms / 1000).toStringAsFixed(2)} s / '
          '${(v.durationMs / 1000).toStringAsFixed(2)} s',
          style: text.bodySmall,
        ),
        ExpansionTile(
          title: Text(
            _skipped.isEmpty
                ? 'Everything in this frame was drawn'
                : 'Not drawn in this frame (${_skipped.length})',
          ),
          children: [
            SizedBox(
              height: 160,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final s in _skipped) Text(s, style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
