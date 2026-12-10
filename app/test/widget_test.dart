import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motive/core/am_core.dart';
import 'package:motive/core/project_source.dart';
import 'package:motive/core/am_render.dart';
import 'package:motive/main.dart';

class FakeSource implements ProjectSource {
  FakeSource(this.next);
  Future<PickedProject?> Function() next;
  @override
  Future<PickedProject?> pick() => next();
}

Inspection sample() => Inspection({
  'scene': {
    'title': 'demo',
    'width': '1080',
    'height': '1920',
    'fps': '60',
    'total_time': '2015',
    'amver': '1028427',
    'amplatform': 'android',
  },
  'layers': [
    {
      'kind': 'shape',
      'id': '1',
      'label': 'box',
      'start_time': '0',
      'end_time': '2015',
      'parent': null,
      'group_depth': 0,
      'effects': <String>[],
      'keyframed': ['transform/location'],
    },
  ],
  'unknown_elements': {'mystery': 2},
});

Future<void> pump(WidgetTester t, ProjectSource source, Inspector inspector) =>
    t.pumpWidget(MotiveApp(source: source, inspector: inspector));

void main() {
  final bytes = Uint8List.fromList([1]);

  testWidgets('empty, then loaded', (t) async {
    await pump(
      t,
      FakeSource(() async => PickedProject('a.xml', bytes)),
      (_) async => sample(),
    );
    expect(find.textContaining('only read, never changed'), findsOneWidget);
    await t.tap(find.text('Open project XML'));
    await t.pumpAndSettle();
    expect(find.text('demo'), findsOneWidget);
    expect(find.text('box'), findsOneWidget);
    expect(find.textContaining('animated: transform/location'), findsOneWidget);
    expect(find.textContaining('mystery ×2'), findsOneWidget);
    expect(find.text('Open another'), findsOneWidget);
  });

  testWidgets('cancel keeps the empty state', (t) async {
    await pump(t, FakeSource(() async => null), (_) async => sample());
    await t.tap(find.text('Open project XML'));
    await t.pumpAndSettle();
    expect(find.text('Open project XML'), findsOneWidget);
  });

  testWidgets('parse failure shows the reason and a retry', (t) async {
    await pump(
      t,
      FakeSource(() async => PickedProject('bad.xml', bytes)),
      (_) async => throw InspectFailure('DOCTYPE declarations are not allowed'),
    );
    await t.tap(find.text('Open project XML'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('DOCTYPE declarations are not allowed'),
      findsOneWidget,
    );
    expect(find.text('Try another file'), findsOneWidget);
  });

  testWidgets('too large file is refused before parsing', (t) async {
    await pump(
      t,
      FakeSource(() async => throw ProjectTooLarge(maxProjectBytes + 1)),
      (_) async => fail('must not parse'),
    );
    await t.tap(find.text('Open project XML'));
    await t.pumpAndSettle();
    expect(find.textContaining('the limit is'), findsOneWidget);
  });

  testWidgets('shows a loading state while parsing', (t) async {
    await pump(
      t,
      FakeSource(() async => PickedProject('slow.xml', bytes)),
      (_) => Future.delayed(const Duration(seconds: 1), sample),
    );
    await t.tap(find.text('Open project XML'));
    await t.pump();
    expect(find.text('Reading slow.xml…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('demo'), findsOneWidget);
  });

  testWidgets('editor shows loading, then the failure', (t) async {
    final opened = Completer<Viewer>();
    await t.pumpWidget(
      MotiveApp(
        source: FakeSource(() async => PickedProject('a.xml', bytes)),
        inspector: (_) async => sample(),
        opener: (_, _) => opened.future,
      ),
    );
    await t.tap(find.text('Open project XML'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('a'), findsOneWidget);
    expect(find.byTooltip('Back to projects'), findsOneWidget);
    expect(find.text('Preparing the renderer…'), findsOneWidget);
    opened.completeError(RenderFailure('no GPU adapter'));
    await t.pump();
    expect(find.text('Could not open: no GPU adapter'), findsOneWidget);
  });
}
