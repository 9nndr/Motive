// Anything that goes wrong inside Motive: shown on screen with its details, kept in the error
// log, and one tap from the clipboard or the share sheet so it can be sent on.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'motive_settings.dart' show appVersion, logError;

/// Where the reporter pushes its page: the app's own navigator.
final crashNavigatorKey = GlobalKey<NavigatorState>();

const _media = MethodChannel('motive/media');

/// One thing that went wrong, ready to paste into a message.
@immutable
class CrashReport {
  const CrashReport({
    required this.message,
    required this.stack,
    required this.when,
    this.where = '',
    this.fatal = false,
  });

  final String message;
  final String stack;
  final DateTime when;

  /// What was being done, in words: "Editor: opening the project".
  final String where;

  /// The app could not carry on, rather than caught it and kept going.
  final bool fatal;

  String get title => fatal ? 'توقف التطبيق' : 'حدث خطأ';

  /// The report as text: the phone and the version first, then what went wrong.
  String get full {
    final b = StringBuffer()
      ..writeln('تقرير خطأ من Motive')
      ..writeln('الإصدار: $appVersion')
      ..writeln('النظام: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
      ..writeln('الوقت: ${when.toIso8601String()}')
      ..writeln('اللغة: ${ui.PlatformDispatcher.instance.locale.toLanguageTag()}');
    if (where.isNotEmpty) b.writeln('أثناء: $where');
    b
      ..writeln()
      ..writeln('الخطأ:')
      ..writeln(message);
    if (stack.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln('التفاصيل:')
        ..writeln(stack.trim());
    }
    return b.toString();
  }

  /// A file name no phone will refuse.
  String get fileName =>
      'motive-error-${when.toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 14)}.txt';
}

/// The newest report, so the page can be opened again from Settings.
final lastCrash = ValueNotifier<CrashReport?>(null);

var _showing = false;

/// Records [error] and puts its report on screen. Never throws: a reporter that fails is worse
/// than no reporter.
void reportCrash(Object error, StackTrace? stack, {String where = '', bool fatal = false}) {
  try {
    final report = CrashReport(
      message: error.toString(),
      stack: stack?.toString() ?? '',
      when: DateTime.now(),
      where: where,
      fatal: fatal,
    );
    lastCrash.value = report;
    logError('${fatal ? 'FATAL ' : ''}${where.isEmpty ? '' : '$where: '}${report.message}'
        '${report.stack.isEmpty ? '' : '\n${report.stack.split('\n').take(12).join('\n')}'}');
    _show(report);
  } catch (_) {
    // Nothing to do: the report must not become the next error.
  }
}

void _show(CrashReport report) {
  final nav = crashNavigatorKey.currentState;
  if (nav == null || _showing) return;
  _showing = true;
  nav
      .push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => CrashReportPage(report: report),
        ),
      )
      .whenComplete(() => _showing = false);
}

/// Uncaught errors, from the framework and from the engine's own thread.
void installCrashReporter() {
  final shown = FlutterError.onError;
  FlutterError.onError = (details) {
    shown?.call(details);
    // A failed assertion while drawing is a bug worth showing, but the app keeps running.
    reportCrash(
      details.exception,
      details.stack,
      where: details.library ?? '',
      fatal: details.silent,
    );
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    reportCrash(error, stack, fatal: true);
    return true; // Handled: the app stays up and the user sees why it stumbled.
  };
}

/// Runs [body] with the reporter around it, so an error thrown before the first frame still
/// lands on screen instead of closing the app.
void runGuarded(void Function() body) {
  runZonedGuarded(body, (error, stack) {
    reportCrash(error, stack, fatal: true);
  });
}

/// The report on screen: what happened, the details, and a way to send them.
class CrashReportPage extends StatelessWidget {
  const CrashReportPage({super.key, required this.report});

  final CrashReport report;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: report.full));
    if (context.mounted) _said(context, 'تم نسخ التقرير');
  }

  Future<void> _share(BuildContext context) async {
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/export');
      await dir.create(recursive: true);
      final file = File('${dir.path}/${report.fileName}');
      await file.writeAsString(report.full);
      await _media.invokeMethod<void>('share', {'path': file.path, 'mime': 'text/plain'});
    } catch (e) {
      if (context.mounted) _said(context, 'تعذّرت المشاركة: $e');
    }
  }

  void _said(BuildContext context, String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff1e2239);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        title: Text(report.title),
        leading: IconButton(
          tooltip: 'إغلاق',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الإصدار $appVersion · ${Platform.operatingSystem}',
                    style: const TextStyle(fontSize: 12, color: Color(0xff5b6079)),
                  ),
                  if (report.where.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'أثناء: ${report.where}',
                        style: const TextStyle(fontSize: 13, color: Color(0xff5b6079)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    report.message,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xfff4f5fa),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    report.full,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.5,
                      color: ink,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _copy(context),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('نسخ'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _share(context),
                      icon: const Icon(Icons.share, size: 18),
                      label: const Text('مشاركة'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('إغلاق'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
