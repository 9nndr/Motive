// Arabic interface, checked in the real widget tree without a device: the home screen must
// come up right to left with Arabic text and none of the English it replaced.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motive/ar_effects.dart';
import 'package:motive/core/am_core.dart';
import 'package:motive/core/am_render.dart';
import 'package:motive/core/project_source.dart';
import 'package:motive/core/project_store.dart';
import 'package:motive/main.dart';

class FakeSource implements ProjectSource {
  FakeSource(this.next);
  Future<PickedProject?> Function() next;
  @override
  Future<PickedProject?> pick() => next();

  @override
  Future<PickedProject> link(
    String url, {
    void Function(int received, int? total)? onProgress,
  }) async =>
      PickedProject('linked.xml', Uint8List.fromList('<scene/>'.codeUnits));
}

Inspection sample([Uint8List? bytes]) => Inspection({
  'scene': {
    'template_link': null,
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

/// Projects in memory: widget tests run in fake time, where real file reads never finish.
class MemoryStore implements ProjectStore {
  final projects = <String, Uint8List>{};
  var _next = 0;

  @override
  Future<List<StoredProject>> list() async => [
    for (final id in projects.keys.toList().reversed) StoredProject(id),
  ];

  @override
  Future<StoredProject> add(PickedProject picked) async {
    final id = '${_next++}';
    projects[id] = picked.bytes;
    return StoredProject(id);
  }

  @override
  Future<Uint8List> read(StoredProject p) async => projects[p.id]!;

  @override
  Future<void> write(StoredProject p, Uint8List bytes) async =>
      projects[p.id] = bytes;

  @override
  Future<void> delete(StoredProject p) async => projects.remove(p.id);

  @override
  Future<StoredProject> duplicate(StoredProject p, Uint8List xml) =>
      add(PickedProject('copy.xml', xml));

  @override
  Future<Uint8List?> thumbnail(StoredProject p) async => null;

  @override
  Future<void> keepThumbnail(StoredProject p, Uint8List png) async {}

  @override
  Future<List<DateTime>> versions(StoredProject p) async => const [];

  @override
  Future<void> restore(StoredProject p, DateTime version) async {}
}

Future<Viewer> noGpu(Uint8List _, String? _) async =>
    throw RenderFailure('no GPU in tests');

/// A font with Arabic glyphs, so a screenshot shows the words instead of boxes.
/// flutter_test ships no Arabic font; the app leans on the phone's own.
Future<void> loadArabicFont() async {
  final path = Platform.environment['AR_FONT'];
  if (path == null || !File(path).existsSync()) return;
  final bytes = File(path).readAsBytesSync();
  for (final family in ['Roboto', 'SpaceGrotesk']) {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

Future<void> pump(
  WidgetTester t,
  ProjectSource source, {
  MemoryStore? store,
  Size size = const Size(412, 892),
  double ratio = 2,
}) async {
  t.view.physicalSize = size * ratio;
  t.view.devicePixelRatio = ratio;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MotiveApp(
      source: source,
      inspector: (b) async => sample(b),
      store: Future.value(store ?? MemoryStore()),
      opener: noGpu,
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

bool hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

void main() {
  testWidgets('the home screen comes up Arabic and right to left', (t) async {
    await pump(t, FakeSource(() async => null));

    final context = t.element(find.byType(Scaffold).first);
    expect(
      Directionality.of(context),
      TextDirection.rtl,
      reason: 'the whole app must lay out right to left',
    );

    expect(find.text('لا توجد مشاريع بعد!'), findsOneWidget);

    // The English it replaced is gone from the same screen.
    for (final english in [
      'No projects... yet!',
      'Import',
      'Choose File',
      'Tools',
      'Settings',
      'New project',
    ]) {
      expect(find.text(english), findsNothing, reason: english);
    }

    // Nothing English survives in the visible text: every rendered string with letters is
    // Arabic, a number, or a symbol.
    final texts = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    expect(texts.where(hasArabic).length, greaterThan(2), reason: texts.join(' | '));
    // "Motive" is the app's name in every language.
    final latin = texts
        .where((s) => RegExp(r'[A-Za-z]{2,}').hasMatch(s))
        .where((s) => s.trim() != 'Motive')
        .toList();
    expect(latin, isEmpty, reason: 'untranslated: ${latin.join(" | ")}');
  });

  testWidgets('a project card is Arabic too', (t) async {
    final store = MemoryStore();
    await store.add(PickedProject('a.xml', Uint8List.fromList('<scene/>'.codeUnits)));
    await pump(t, FakeSource(() async => null), store: store);
    expect(find.text('المشاريع'), findsWidgets);
    final latin = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .where((s) => RegExp(r'[A-Za-z]{2,}').hasMatch(s))
        .toList();
    // A card shows the project's own numbers and units; anything else English is a miss.
    final words = latin.where(
      (s) => RegExp(r'\b(Import|Tools|Settings|project|Project|New|Close|Cancel|Done|Save)\b').hasMatch(s),
    );
    expect(words, isEmpty, reason: words.join(' | '));
  });

  testWidgets('screenshots of the Arabic home screen', (t) async {
    await loadArabicFont();
    await pump(t, FakeSource(() async => null));
    await expectLater(
      find.byType(MotiveApp),
      matchesGoldenFile('goldens/home_ar.png'),
    );
  });

  test('the effect tables carry Arabic, with the English kept as the identity', () {
    expect(arEffect('Add'), isNot('Add'));
    expect(hasArabic(arEffect('Add')), isTrue);
    // An effect AM does not ship keeps its own name, so it still matches its XML.
    expect(arEffect('SomeEffectThatDoesNotExist'), 'SomeEffectThatDoesNotExist');
  });
}
