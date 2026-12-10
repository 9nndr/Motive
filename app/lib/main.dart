import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'core/am_core.dart';
import 'core/project_source.dart';
import 'editor_page.dart';

void main() {
  runApp(MotiveApp(source: FilePickerSource(), inspector: inspectInBackground));
}

typedef Inspector = Future<Inspection> Function(Uint8List bytes);

class MotiveApp extends StatelessWidget {
  const MotiveApp({
    super.key,
    required this.source,
    required this.inspector,
    this.opener = openEditor,
  });

  final ProjectSource source;
  final Inspector inspector;
  final EditorOpener opener;

  @override
  Widget build(BuildContext context) {
    // Draft styling: no design direction exists yet (no DESIGN.md).
    const seed = Colors.indigo;
    return MaterialApp(
      title: 'Motive',
      theme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: InspectorPage(source: source, inspector: inspector, opener: opener),
    );
  }
}

sealed class _State {}

class _Empty extends _State {}

class _Loading extends _State {
  _Loading(this.name);
  final String name;
}

class _Failed extends _State {
  _Failed(this.message);
  final String message;
}

class _Loaded extends _State {
  _Loaded(this.name, this.bytes, this.inspection, this.mediaDir);
  final String name;
  final Uint8List bytes;
  final String? mediaDir;
  final Inspection inspection;
}

class InspectorPage extends StatefulWidget {
  const InspectorPage({
    super.key,
    required this.source,
    required this.inspector,
    this.opener = openEditor,
  });

  final ProjectSource source;
  final Inspector inspector;
  final EditorOpener opener;

  @override
  State<InspectorPage> createState() => _InspectorPageState();
}

class _InspectorPageState extends State<InspectorPage> {
  _State _state = _Empty();

  Future<void> _open() async {
    try {
      final picked = await widget.source.pick();
      if (picked == null) return; // Cancelled: keep what was shown.
      setState(() => _state = _Loading(picked.name));
      final inspection = await widget.inspector(picked.bytes);
      if (mounted) {
        setState(
          () => _state = _Loaded(
            picked.name,
            picked.bytes,
            inspection,
            picked.mediaDir,
          ),
        );
      }
    } on InspectFailure catch (e) {
      if (mounted) {
        setState(
          () => _state = _Failed('Not a readable Alight Motion XML export: $e'),
        );
      }
    } on ProjectTooLarge catch (e) {
      if (mounted) setState(() => _state = _Failed(e.toString()));
    } catch (e) {
      if (mounted) {
        setState(() => _state = _Failed('Could not open the file: $e'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Motive · draft')),
      floatingActionButton: _state is _Loaded
          ? FloatingActionButton.extended(
              onPressed: _open,
              icon: const Icon(Icons.folder_open),
              label: const Text('Open another'),
            )
          : null,
      body: SafeArea(
        child: switch (_state) {
          _Empty() => _Message(
            icon: Icons.description_outlined,
            text:
                'Open an XML project exported from Alight Motion '
                '(Export > XML). The file is only read, never changed.',
            action: FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.folder_open),
              label: const Text('Open project XML'),
            ),
          ),
          _Loading(:final name) => _Message(
            icon: null,
            text: 'Reading $name…',
            action: const CircularProgressIndicator(),
          ),
          _Failed(:final message) => _Message(
            icon: Icons.error_outline,
            text: message,
            action: FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.folder_open),
              label: const Text('Try another file'),
            ),
          ),
          _Loaded(
            :final name,
            :final bytes,
            :final inspection,
            :final mediaDir,
          ) =>
            _InspectionView(
              name,
              inspection,
              onEdit: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EditorPage(
                    name: name,
                    bytes: bytes,
                    mediaDir: mediaDir,
                    opener: widget.opener,
                  ),
                ),
              ),
            ),
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    required this.action,
  });

  final IconData? icon;
  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            action,
          ],
        ),
      ),
    );
  }
}

class _InspectionView extends StatelessWidget {
  const _InspectionView(this.name, this.inspection, {required this.onEdit});

  final String name;
  final Inspection inspection;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final s = inspection.scene;
    final text = Theme.of(context).textTheme;
    final unknown = inspection.unknownElements;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Text(s.title ?? '(untitled)', style: text.headlineSmall),
        Text(name, style: text.bodySmall),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit),
            label: const Text('Edit'),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Fact('Size', '${s.width ?? '?'} × ${s.height ?? '?'}'),
            _Fact('FPS', s.fps ?? '?'),
            _Fact('Length', s.totalTime == null ? '?' : '${s.totalTime} ms'),
            _Fact('App build', '${s.amver ?? '?'} (${s.amplatform ?? '?'})'),
          ],
        ),
        if (unknown.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('Elements not recognized yet'),
              subtitle: Text(
                unknown.entries.map((e) => '${e.key} ×${e.value}').join(', '),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text('Layers (${inspection.layers.length})', style: text.titleMedium),
        if (inspection.layers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('This project has no layers.'),
          ),
        for (final l in inspection.layers) _LayerTile(l),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => Chip(label: Text('$label: $value'));
}

class _LayerTile extends StatelessWidget {
  const _LayerTile(this.layer);

  final LayerInfo layer;

  @override
  Widget build(BuildContext context) {
    final details = [
      layer.kind,
      '${layer.startTime ?? '?'}–${layer.endTime ?? '?'} ms',
      if (layer.effects.isNotEmpty) '${layer.effects.length} effects',
      if (layer.keyframed.isNotEmpty) 'animated: ${layer.keyframed.join(', ')}',
      if (layer.parent != null) 'parent ${layer.parent}',
    ];
    return Padding(
      padding: EdgeInsets.only(left: 16.0 * layer.groupDepth),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(switch (layer.kind) {
          'audio' => Icons.music_note,
          'text' => Icons.text_fields,
          'embedScene' => Icons.folder_outlined,
          'nullobj' => Icons.control_camera,
          _ => Icons.crop_square,
        }),
        title: Text(layer.label ?? '(no label)'),
        subtitle: Text(details.join(' · ')),
      ),
    );
  }
}
