import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'core/am_render.dart';
import 'core/project_source.dart';

/// Opens a project for editing: the default extracts the bundled AM assets and opens a [Viewer].
typedef EditorOpener = Future<Viewer> Function(Uint8List bytes);

Future<Viewer> openEditor(Uint8List bytes) async =>
    Viewer.open(bytes, await extractAmAssets());

/// Lets the user store a file; false if they cancel.
typedef ProjectSaver = Future<bool> Function(String name, Uint8List bytes);

/// Shapes the add menu offers: AM's live shape ids and their labels.
const _shapes = {
  'rect': 'Rectangle',
  'circle': 'Circle',
  'triangle': 'Triangle',
  'star': 'Star',
};

/// AM blend mode ids, as AM writes them.
const _blendModes = [
  'normal', 'multiply', 'screen', 'mask', 'clipping-mask', 'exclude', 'diff', //
  'exclusion', 'lighten', 'darken', 'lighter-color', 'darker-color', //
  'color-burn', 'linear-burn', 'color-dodge', 'linear-dodge', 'overlay', //
  'soft-light', 'hard-light', 'soft-overlay', 'vivid-light', 'linear-light', //
  'pin-light', 'hue', 'saturation', 'color', 'luminance', 'subtract', 'divide',
];

/// Easing presets in AM's text form; values come from AM's own exports.
const _easings = {
  'linear': 'Linear',
  'cubicBezier 0.42 0.0 0.58 1.0': 'Ease in-out',
  'cubicBezier 0.42 0.0 1.0 1.0': 'Ease in',
  'cubicBezier 0.0 0.0 0.58 1.0': 'Ease out',
};

/// The values the property panel edits, with their labels and field names.
const _props = [
  ('location', 'Position', ['X', 'Y', 'Z']),
  ('scale', 'Scale (1 = 100%)', ['X', 'Y']),
  ('rotation', 'Rotation (°)', ['']),
  ('opacity', 'Opacity (0–1)', ['']),
  ('fill_color', 'Fill color (#AARRGGBB)', null),
];

/// The frame at the playhead, the layer list, and the selected layer's properties.
class EditorPage extends StatefulWidget {
  const EditorPage({
    super.key,
    required this.name,
    required this.bytes,
    required this.opener,
    this.saver = saveProject,
  });

  final String name;
  final Uint8List bytes;
  final EditorOpener opener;
  final ProjectSaver saver;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  Viewer? _viewer;
  String? _error;
  ui.Image? _image;
  List<String> _skipped = const [];
  List<Layer> _layers = const [];
  List<int>? _selected;
  bool _canUndo = false, _canRedo = false;
  int _ms = 0;

  // The time asked for while a render runs; rendered when it finishes.
  int? _pending;
  bool _rendering = false;
  // Native calls still running; the viewer is closed only after the last one.
  int _inFlight = 0;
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
    if (_inFlight == 0) _viewer?.close();
    _image?.dispose();
    super.dispose();
  }

  /// Runs one native call and closes the viewer afterwards if the page is gone.
  Future<T> _call<T>(Future<T> Function(Viewer v) f) async {
    final v = _viewer!;
    _inFlight++;
    try {
      return await f(v);
    } finally {
      _inFlight--;
      if (_disposed && _inFlight == 0) v.close();
    }
  }

  int get _frameMs {
    final fphs = _viewer?.fphs ?? 3000;
    return fphs > 0 ? (100000 / fphs).round() : 33;
  }

  int get _endMs {
    final d = _viewer?.durationMs ?? 0;
    return d > 0 ? d - 1 : 0;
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
    _rendering = true;
    int? next = ms;
    while (next != null && !_disposed) {
      _pending = null;
      final at = next;
      try {
        final frame = await _call((v) => v.render(at));
        final layers = await _call((v) => v.layers(at));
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
          _layers = layers;
          if (_selected != null && _find(_selected!) == null) _selected = null;
          _error = null;
        });
      } catch (e) {
        if (_disposed) break;
        setState(() => _error = 'Could not render: $e');
      }
      next = _pending;
    }
    _rendering = false;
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

  Layer? _find(List<int> path, [List<Layer>? list]) {
    for (final l in list ?? _layers) {
      if (_samePath(l.path, path)) return l;
      final hit = _find(path, l.children);
      if (hit != null) return hit;
    }
    return null;
  }

  static bool _samePath(List<int> a, List<int> b) =>
      a.length == b.length &&
      Iterable.generate(a.length).every((i) => a[i] == b[i]);

  /// The list holding the layer at [path], top layer first.
  List<Layer> _siblings(List<int> path) {
    if (path.length == 1) return _layers;
    return _find(path.sublist(0, path.length - 1))?.children ?? const [];
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _setUndo(EditState s) => setState(() {
    _canUndo = s.canUndo;
    _canRedo = s.canRedo;
  });

  Future<void> _edit(Map<String, Object?> op) async {
    try {
      final s = await _call((v) => v.apply(op));
      if (_disposed) return;
      _setUndo(s);
      _show(_ms.clamp(0, _endMs));
    } on RenderFailure catch (e) {
      _message('Not changed: $e');
    }
  }

  Future<void> _undo({bool redo = false}) async {
    final s = await _call((v) => v.undo(redo: redo));
    if (_disposed) return;
    _setUndo(s);
    _show(_ms.clamp(0, _endMs));
  }

  Future<void> _save() async {
    try {
      final xml = await _call((v) => v.save());
      final name = widget.name.toLowerCase().endsWith('.xml')
          ? widget.name
          : '${widget.name}.xml';
      final saved = await widget.saver(name, utf8.encode(xml));
      _message(saved ? 'Saved $name' : 'Not saved');
    } catch (e) {
      _message('Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewer = _viewer;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _canUndo ? _undo : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: _canRedo ? () => _undo(redo: true) : null,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: 'Save as XML',
            onPressed: viewer == null ? null : _save,
            icon: const Icon(Icons.save_alt),
          ),
        ],
      ),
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
            : _editor(context, viewer),
      ),
    );
  }

  Widget _editor(BuildContext context, Viewer v) {
    final theme = Theme.of(context);
    final selected = _selected == null ? null : _find(_selected!);
    return Column(
      children: [
        Expanded(
          flex: 5,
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
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        _transport(theme),
        const Divider(height: 1),
        Expanded(
          flex: 5,
          child: selected == null
              ? _layerList(theme)
              : _properties(theme, selected),
        ),
      ],
    );
  }

  Widget _transport(ThemeData theme) {
    final end = _endMs;
    final skipped = _skipped.isEmpty ? '' : ' · ${_skipped.length} not drawn';
    return Padding(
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Slider(
                  value: _ms.clamp(0, end).toDouble(),
                  max: end.toDouble(),
                  onChanged: end > 0 ? (x) => _show(x.round()) : null,
                ),
                GestureDetector(
                  onTap: _skipped.isEmpty ? null : _showSkipped,
                  child: Text(
                    '${_seconds(_ms)} / ${_seconds(_viewer!.durationMs)}$skipped',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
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
    );
  }

  void _showSkipped() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Not drawn in this frame',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final s in _skipped) Text(s),
        ],
      ),
    );
  }

  // ---- Layer list ----

  Widget _layerList(ThemeData theme) {
    final rows = <(Layer, int)>[];
    void walk(List<Layer> list, int depth) {
      for (final l in list) {
        rows.add((l, depth));
        walk(l.children, depth + 1);
      }
    }

    walk(_layers, 0);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Layers', style: theme.textTheme.titleSmall),
              ),
              PopupMenuButton<String>(
                tooltip: 'Add shape',
                icon: const Icon(Icons.add),
                onSelected: (shape) => _edit({
                  'op': 'add_shape',
                  'parent': <int>[],
                  'shape': shape,
                  'label': _shapes[shape],
                }),
                itemBuilder: (_) => [
                  for (final e in _shapes.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value)),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No layers yet. Add a shape with +.'))
              : ListView(
                  children: [
                    for (final (l, depth) in rows) _layerRow(theme, l, depth),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _layerRow(ThemeData theme, Layer l, int depth) {
    final duration = _viewer!.durationMs.clamp(1, 1 << 31).toDouble();
    return ListTile(
      contentPadding: EdgeInsets.only(left: 4.0 + 16 * depth, right: 16),
      leading: IconButton(
        tooltip: l.hidden ? 'Show' : 'Hide',
        onPressed: () =>
            _edit({'op': 'set_hidden', 'path': l.path, 'hidden': !l.hidden}),
        icon: Icon(l.hidden ? Icons.visibility_off : Icons.visibility),
      ),
      title: Text(
        l.label.isEmpty ? l.kind : l.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: l.hidden ? TextStyle(color: theme.disabledColor) : null,
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: _TimeBar(
          start: l.startMs / duration,
          end: l.endMs / duration,
          playhead: _ms / duration,
          color: theme.colorScheme.primary,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => setState(() => _selected = l.path),
    );
  }

  // ---- Property panel ----

  Widget _properties(ThemeData theme, Layer l) {
    final siblings = _siblings(l.path);
    final row = siblings.indexWhere((s) => s.id == l.id);
    // The list shows the top layer first; ops count from the bottom.
    final index = siblings.length - 1 - row;
    final span = (l.endMs - l.startMs).clamp(1, 1 << 31);
    final t = (_ms - l.startMs) / span;
    final keyTimes = <double>{
      for (final p in l.props.values) ...p.keys.map((k) => k.t),
    }.toList()..sort();
    final visual = !const ['audio', 'camera', 'null'].contains(l.kind);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Back to layers',
              onPressed: () => setState(() => _selected = null),
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: InkWell(
                onTap: () => _rename(l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    l.label.isEmpty ? l.kind : l.label,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Move up',
              onPressed: index < siblings.length - 1
                  ? () => _edit({
                      'op': 'move',
                      'path': l.path,
                      'index': index + 1,
                    })
                  : null,
              icon: const Icon(Icons.arrow_upward),
            ),
            IconButton(
              tooltip: 'Move down',
              onPressed: index > 0
                  ? () => _edit({
                      'op': 'move',
                      'path': l.path,
                      'index': index - 1,
                    })
                  : null,
              icon: const Icon(Icons.arrow_downward),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (a) => switch (a) {
                'rename' => _rename(l),
                'duplicate' => _edit({'op': 'duplicate', 'path': l.path}),
                'hide' => _edit({
                  'op': 'set_hidden',
                  'path': l.path,
                  'hidden': !l.hidden,
                }),
                _ => _edit({'op': 'remove', 'path': l.path}),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
                const PopupMenuItem(
                  value: 'duplicate',
                  child: Text('Duplicate'),
                ),
                PopupMenuItem(
                  value: 'hide',
                  child: Text(l.hidden ? 'Show' : 'Hide'),
                ),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        if (keyTimes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final k in keyTimes)
                  ActionChip(
                    avatar: const Icon(Icons.diamond, size: 16),
                    label: Text(_seconds((l.startMs + k * span).round())),
                    onPressed: () =>
                        _show((l.startMs + k * span).round().clamp(0, _endMs)),
                  ),
              ],
            ),
          ),
        _section(theme, 'Timing (ms)', [
          Expanded(
            child: _NumField(
              label: 'Start',
              value: l.startMs.toDouble(),
              onSubmitted: (v) => _edit({
                'op': 'set_timing',
                'path': l.path,
                'start_ms': v.round(),
                'end_ms': l.endMs,
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _NumField(
              label: 'End',
              value: l.endMs.toDouble(),
              onSubmitted: (v) => _edit({
                'op': 'set_timing',
                'path': l.path,
                'start_ms': l.startMs,
                'end_ms': v.round(),
              }),
            ),
          ),
        ]),
        if (visual)
          _section(theme, 'Blend mode', [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _blendModes.contains(l.blending) ? l.blending : 'normal',
                onChanged: (m) =>
                    _edit({'op': 'set_blending', 'path': l.path, 'mode': m}),
                items: [
                  for (final m in _blendModes)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
              ),
            ),
          ]),
        for (final (prop, label, fields) in _props)
          if (l.props[prop] case final state?)
            _propRow(theme, l, prop, label, fields, state, t, span),
      ],
    );
  }

  Widget _section(ThemeData theme, String title, List<Widget> children) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.labelLarge),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: children,
            ),
          ],
        ),
      );

  Widget _propRow(
    ThemeData theme,
    Layer l,
    String prop,
    String label,
    List<String>? fields,
    PropState state,
    double t,
    int span,
  ) {
    // A keyframe within half a frame of the playhead counts as "here".
    final tolerance = _frameMs / 2 / span;
    final here = state.keyed
        ? state.keys.indexWhere((k) => (k.t - t).abs() <= tolerance)
        : -1;
    final at = here >= 0 ? state.keys[here].t : t;
    void set(List<double> value) => _edit({
      'op': 'set_value',
      'path': l.path,
      'prop': prop,
      'value': value,
      'at': at,
    });

    final inputs = fields == null
        ? [
            Expanded(
              child: _ColorField(value: state.value, onSubmitted: set),
            ),
          ]
        : [
            for (
              var i = 0;
              i < fields.length && i < state.value.length;
              i++
            ) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _NumField(
                  label: fields[i],
                  value: state.value[i],
                  onSubmitted: (v) => set([...state.value]..[i] = v),
                ),
              ),
            ],
          ];
    final easing = here >= 0 ? state.keys[here].easing : null;
    return _section(theme, label, [
      ...inputs,
      IconButton(
        tooltip: !state.keyed
            ? 'Animate: add a keyframe here'
            : here >= 0
            ? 'Remove this keyframe'
            : 'Add a keyframe here',
        onPressed: () => _edit(
          !state.keyed
              ? {
                  'op': 'set_keyed',
                  'path': l.path,
                  'prop': prop,
                  'keyed': true,
                  'at': t,
                }
              : here >= 0
              ? {
                  'op': 'remove_keyframe',
                  'path': l.path,
                  'prop': prop,
                  'index': here,
                }
              : {
                  'op': 'set_value',
                  'path': l.path,
                  'prop': prop,
                  'value': state.value,
                  'at': t,
                },
        ),
        icon: Icon(
          !state.keyed
              ? Icons.diamond_outlined
              : here >= 0
              ? Icons.diamond
              : Icons.add_circle_outline,
        ),
      ),
      if (state.keyed)
        IconButton(
          tooltip: 'Stop animating: keep the value here',
          onPressed: () => _edit({
            'op': 'set_keyed',
            'path': l.path,
            'prop': prop,
            'keyed': false,
            'at': t,
          }),
          icon: const Icon(Icons.timer_off_outlined),
        ),
      if (easing != null)
        DropdownButton<String>(
          value: easing,
          onChanged: (e) => _edit({
            'op': 'set_easing',
            'path': l.path,
            'prop': prop,
            'index': here,
            'easing': e,
          }),
          items: [
            for (final e in {..._easings.keys, easing})
              DropdownMenuItem(value: e, child: Text(_easings[e] ?? 'Custom')),
          ],
        ),
    ]);
  }

  Future<void> _rename(Layer l) async {
    final controller = TextEditingController(text: l.label);
    final label = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename layer'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (label != null && label != l.label) {
      _edit({'op': 'set_label', 'path': l.path, 'label': label});
    }
  }
}

String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(2)} s';

String _number(double v) {
  final s = v.toStringAsFixed(3);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// Where a layer sits on the project's timeline, with the playhead.
class _TimeBar extends StatelessWidget {
  const _TimeBar({
    required this.start,
    required this.end,
    required this.playhead,
    required this.color,
  });

  final double start, end, playhead;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 6,
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        double x(double f) => (f.clamp(0.0, 1.0)) * w;
        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: color.withValues(alpha: 0.12)),
            ),
            Positioned(
              left: x(start),
              width: (x(end) - x(start)).clamp(1.0, w),
              top: 0,
              bottom: 0,
              child: ColoredBox(color: color.withValues(alpha: 0.6)),
            ),
            Positioned(
              left: x(playhead),
              width: 2,
              top: 0,
              bottom: 0,
              child: ColoredBox(color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
        );
      },
    ),
  );
}

/// A text field that commits on Enter or when it loses focus, and follows [value] while idle.
class _TextCommitField extends StatefulWidget {
  const _TextCommitField({
    required this.text,
    required this.label,
    required this.parse,
    required this.onCommit,
    this.keyboardType,
  });

  final String text;
  final String label;

  /// Returns null for text that is not valid.
  final Object? Function(String) parse;
  final void Function(Object) onCommit;
  final TextInputType? keyboardType;

  @override
  State<_TextCommitField> createState() => _TextCommitFieldState();
}

class _TextCommitFieldState extends State<_TextCommitField> {
  late final _controller = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_TextCommitField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.text != _controller.text) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_controller.text == widget.text) return;
    final v = widget.parse(_controller.text.trim());
    if (v == null) {
      _controller.text = widget.text;
    } else {
      widget.onCommit(v);
    }
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    keyboardType: widget.keyboardType,
    textInputAction: TextInputAction.done,
    decoration: InputDecoration(
      labelText: widget.label.isEmpty ? null : widget.label,
      isDense: true,
    ),
    onSubmitted: (_) => _commit(),
  );
}

class _NumField extends StatelessWidget {
  const _NumField({
    required this.label,
    required this.value,
    required this.onSubmitted,
  });

  final String label;
  final double value;
  final void Function(double) onSubmitted;

  @override
  Widget build(BuildContext context) => _TextCommitField(
    text: _number(value),
    label: label,
    keyboardType: const TextInputType.numberWithOptions(
      signed: true,
      decimal: true,
    ),
    parse: (s) {
      final v = double.tryParse(s);
      return v != null && v.isFinite ? v : null;
    },
    onCommit: (v) => onSubmitted(v as double),
  );
}

/// `#AARRGGBB`, as AM writes colors.
class _ColorField extends StatelessWidget {
  const _ColorField({required this.value, required this.onSubmitted});

  final List<double> value;
  final void Function(List<double>) onSubmitted;

  @override
  Widget build(BuildContext context) {
    final [r, g, b, a] = value;
    String hex(double c) =>
        (c * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final color = Color.from(alpha: a, red: r, green: g, blue: b);
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TextCommitField(
            text: '#${hex(a)}${hex(r)}${hex(g)}${hex(b)}',
            label: '',
            parse: (s) {
              final m = RegExp(r'^#?([0-9a-fA-F]{8})$').firstMatch(s);
              if (m == null) return null;
              final n = int.parse(m.group(1)!, radix: 16);
              double ch(int shift) => ((n >> shift) & 0xff) / 255;
              return [ch(16), ch(8), ch(0), ch(24)];
            },
            onCommit: (v) => onSubmitted(v as List<double>),
          ),
        ),
      ],
    );
  }
}
