// Drives the editor against the real renderer through FFI. Needs `cargo build --release` in
// render/ and AM's extracted assets in re/ (git-ignored); skipped without them.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motive/core/am_render.dart';
import 'package:motive/editor_page.dart';

void main() {
  const assets = '../re/extracted/assets';
  final skip = Directory(assets).existsSync() ? false : 'no $assets';

  testWidgets('adds, edits, keyframes, undoes and saves a layer', (t) async {
    final xml = Uint8List.fromList(
      utf8.encode(
        '<scene title="t" width="40" height="20" fps="10">'
        '<shape id="1" label="box" startTime="0" endTime="1000" s=".rect">'
        '<transform><location value="20.0,10.0,0.0" /></transform></shape></scene>',
      ),
    );
    String? saved;
    await t.binding.setSurfaceSize(const Size(500, 1400));
    await t.pumpWidget(
      MaterialApp(
        home: EditorPage(
          name: 't.xml',
          bytes: xml,
          opener: (b) => Viewer.open(b, assets),
          saver: (name, bytes) async {
            saved = utf8.decode(bytes);
            return true;
          },
        ),
      ),
    );

    // Lets FFI calls on background isolates finish, then rebuilds, until `done` holds.
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      expect(done(), isTrue);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
    }

    bool shows(String text) => find.text(text).evaluate().isNotEmpty;

    await settle(() => shows('box'));
    expect(find.byIcon(Icons.undo), findsOneWidget);

    await t.tap(find.byTooltip('Add shape'));
    await t.pumpAndSettle();
    await t.tap(find.text('Circle').last);
    await settle(() => shows('Circle'));

    await t.tap(find.text('box'));
    await t.pump();
    expect(find.text('Opacity (0–1)'), findsOneWidget);

    final opacity = find.descendant(
      of: find
          .ancestor(
            of: find.text('Opacity (0–1)'),
            matching: find.byType(Column),
          )
          .first,
      matching: find.byType(TextField),
    );
    await t.enterText(opacity, '0.25');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(() => shows('0.25'));

    // Animate rotation: first keyframe at 0, then one at the last frame with 90°.
    final rotation = find
        .ancestor(of: find.text('Rotation (°)'), matching: find.byType(Column))
        .first;
    await t.tap(
      find.descendant(
        of: rotation,
        matching: find.byIcon(Icons.diamond_outlined),
      ),
    );
    await settle(
      () => find
          .descendant(of: rotation, matching: find.byIcon(Icons.diamond))
          .evaluate()
          .isNotEmpty,
    );
    await t.tap(find.byTooltip('Next frame'));
    await settle(
      () => find
          .descendant(
            of: rotation,
            matching: find.byIcon(Icons.add_circle_outline),
          )
          .evaluate()
          .isNotEmpty,
    );
    await t.enterText(
      find.descendant(of: rotation, matching: find.byType(TextField)),
      '90',
    );
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(() => find.byType(ActionChip).evaluate().length == 2);
    await t.tap(find.descendant(of: rotation, matching: find.text('Linear')));
    await t.pumpAndSettle();
    await t.tap(find.text('Ease out').last);
    await settle(() => shows('Ease out'));

    await t.tap(find.byTooltip('Undo'));
    await settle(() => shows('Linear'));
    await t.tap(find.byTooltip('Redo'));
    await settle(() => shows('Ease out'));

    await t.tap(find.byTooltip('Save as XML'));
    await settle(() => saved != null);
    expect(saved, contains('<opacity value="0.250000" />'));
    expect(saved, contains('e="cubicBezier 0.0 0.0 0.58 1.0"'));
    expect(saved, contains('label="Circle"'));
    expect(find.text('Saved t.xml'), findsOneWidget);

    await t.tap(find.byTooltip('Back to layers'));
    await t.pump();
    expect(find.text('Layers'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  }, skip: skip != false);
}
