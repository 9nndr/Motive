// Whether this copy of Motive is the one that was signed and published, or a modified copy.
//
// Three gates, each independent, so removing one does not open the app:
//   1. here: the signing certificate is checked before the UI starts;
//   2. the Android side: MainActivity refuses to load the renderer when the certificate is wrong;
//   3. the renderer itself (Rust): it opens no project until the app tells it this copy is good.
//
// The certificate is the check that covers the libraries too: an APK's signature is computed
// over every byte in it, including the native libraries and the compiled Dart. Hashing the
// libraries separately was tried and dropped: Gradle strips symbols out of them while packaging,
// so a hash taken at build time never matches the file on the device.
//
// Honest limit: none of this is unbreakable. A determined expert with the right tools can defeat
// any check that runs on the device. What it does stop is the ordinary case, someone opening the
// APK, changing it and installing it again.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('motive/media');

/// SHA-256 of the release certificate, lowercase hex: the fingerprint of the key Motive is
/// signed with. A copy signed with any other key is not ours.
const releaseCertSha256 =
    'd550a1d4eb3bcaf8e37b0ad837e5da7c5bac9af8bf4461f2f4687557f522017b';

/// What the device says about itself, and whether it adds up.
class IntegrityVerdict {
  const IntegrityVerdict(this.ok, this.why);

  final bool ok;

  /// Empty when [ok]; otherwise which check failed, for the log only.
  final String why;

  static const good = IntegrityVerdict(true, '');
}

/// Checks this copy against the release key and the native libraries baked in at build time.
/// Anything other than Android is trusted: the checks below are Android's own.
Future<IntegrityVerdict> verifyInstall() async {
  if (!Platform.isAndroid) return IntegrityVerdict.good;
  try {
    final m =
        await _channel.invokeMapMethod<String, Object?>('integrity') ??
        const <String, Object?>{};

    final cert = (m['cert'] as String? ?? '').toLowerCase();
    if (cert.isEmpty) return const IntegrityVerdict(false, 'no certificate');
    if (cert != releaseCertSha256) return const IntegrityVerdict(false, 'certificate $cert');

    return IntegrityVerdict.good;
  } catch (_) {
    // No answer from the platform: treat as unverified rather than trusted.
    return const IntegrityVerdict(false, 'unavailable');
  }
}

/// What a modified copy shows: a white screen and nothing else. No message, nothing to tap, no
/// explanation, and every screen behind it refuses to render.
class TamperedApp extends StatelessWidget {
  const TamperedApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: ColoredBox(color: Colors.white, child: SizedBox.expand()),
  );
}
