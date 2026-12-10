import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motive/export_page.dart';

void main() {
  test('sizes read as AM writes them', () {
    expect(
      [sizeLabel(876), sizeLabel(10854), sizeLabel(12582912)],
      ['876b', '10.6KB', '12.0MB'],
    );
    expect(sizeLabel(49178048512), '45.8GB');
  });

  testWidgets('estimates the choice and pops it', (t) async {
    ExportChoice? popped;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                popped = await Navigator.of(context).push<ExportChoice>(
                  MaterialPageRoute(
                    builder: (_) => ExportPage(
                      canVideo: true,
                      sceneShort: 1080,
                      fps: 30,
                      videoEstimate: (short) => short * 1024,
                      xmlBytes: 876,
                      freeSpace: 2048,
                    ),
                  ),
                ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('2.0KB'), findsOneWidget); // Available Space
    expect(find.text('1.1MB'), findsOneWidget); // 1080p video
    expect(find.text('MP4 1080p (FHD) 30fps'), findsOneWidget);

    await t.tap(find.byTooltip('Export Resolution'));
    await t.pumpAndSettle();
    await t.tap(find.text('720p (HD)').last);
    await t.pumpAndSettle();
    expect(find.text('720.0KB'), findsOneWidget);

    await t.tap(find.text('XML'));
    await t.pump();
    expect(find.text('876b'), findsOneWidget);

    await t.tap(find.text('Current Frame as PNG'));
    await t.pump();
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    expect(popped, isA<ExportFrame>());
  });
}
