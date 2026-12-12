// Alight Motion's own look: its palette (res/values/colors.xml of AM 5.0.273) and its icons,
// which tools/am_icons.py converts from the APK into assets/am/icons/.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// AM's color names, as its resources spell them.
abstract final class AmColors {
  static const a9 = Color(0xff202332);
  static const a9w5p = Color(0xff2b2e3c);
  static const a10 = Color(0xff191b27);
  static const a11 = Color(0xff141620);
  static const s1 = Color(0xff818390);
  static const s8 = Color(0xff292d40);
  static const s9 = Color(0xff333750);
  static const d2 = Color(0xff979797);
  static const w1 = Color(0xffffffff);
  static const y1 = Color(0xff00ffa8);
  static const accent = Color(0xff00ffa8);
  static const accentMed = Color(0xff29e59c);
  static const slateExtraLight = Color(0xff94b6d9);
  static const gradientTop = Color(0xff0e1317);
  static const gradientBottom = Color(0xff1f233a);
}

/// One of AM's drawables by its resource name, at its own size in dp unless [width] or [height]
/// is given. [color] tints it as `app:tint` does.
class AmIcon extends StatelessWidget {
  const AmIcon(
    this.name, {
    super.key,
    this.color,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  });

  final String name;
  final Color? color;
  final double? width, height;
  final BoxFit fit;

  /// Bitmap drawables; every other name is a converted vector.
  static const _bitmaps = {
    'add_layer_button': 'webp',
    'icon_add_color': 'webp',
    'ac_colorswatch_overlay': 'webp',
    'gradation_type1': 'webp',
    'gradation_type2': 'webp',
    'gradation_type3': 'webp',
    'ic_category_thumbnail_3d': 'webp',
    'ic_category_thumbnail_blur': 'webp',
    'ic_category_thumbnail_colorlight': 'webp',
    'ic_category_thumbnail_drawingedge': 'webp',
    'ic_category_thumbnail_mask': 'webp',
    'ic_category_thumbnail_movetransform': 'webp',
    'ic_category_thumbnail_opacity': 'webp',
    'ic_category_thumbnail_procedural': 'webp',
    'ic_category_thumbnail_repeat': 'webp',
    'ic_category_thumbnail_text': 'webp',
    'ic_category_thumbnail_warp': 'webp',
    'ic_pageindicator_recent': 'webp',
    'ic_pageindicator_recent_select': 'webp',
    'ic_pageindicator_favorite': 'webp',
    'ic_pageindicator_favorite_select': 'webp',
  };

  @override
  Widget build(BuildContext context) {
    final ext = _bitmaps[name];
    if (ext != null) {
      return Image.asset(
        'assets/am/icons/$name.$ext',
        width: width,
        height: height,
        fit: fit,
        color: color,
        colorBlendMode: BlendMode.srcIn,
      );
    }
    return SvgPicture.asset(
      'assets/am/icons/$name.svg',
      width: width,
      height: height,
      fit: fit,
      colorFilter: color == null
          ? null
          : ColorFilter.mode(color!, BlendMode.srcIn),
    );
  }
}

/// [t] without the 0.25 letter spacing M3 gives bodyMedium (the default text style), which
/// AM's TextViews do not have.
ThemeData amTextTheme(ThemeData t) => t.copyWith(
  textTheme: t.textTheme.copyWith(
    bodyMedium: t.textTheme.bodyMedium?.copyWith(letterSpacing: 0),
  ),
);

/// The phone's own activity open (Android 16, as AM's screens get it; seen on the phone): the
/// new page slides in from the right, the page under it slides a quarter to the left, both
/// opaque.
class AmSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const AmSlidePageTransitionsBuilder();

  static final _curve = CurveTween(curve: Curves.easeInOutCubicEmphasized);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 450);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: animation
        .drive(_curve)
        .drive(Tween(begin: const Offset(1, 0), end: Offset.zero)),
    child: SlideTransition(
      position: secondaryAnimation
          .drive(_curve)
          .drive(Tween(begin: Offset.zero, end: const Offset(-0.25, 0))),
      child: child,
    ),
  );
}

/// AM's `previewToast` (activity_edit): white 15 dp text on a #767a88 box with 5 dp corners. It
/// shows at once, stays 1 s and fades out over 0.5 s (EditActivity.F); a new [serial] restarts it.
class AmToast extends StatefulWidget {
  const AmToast({
    super.key,
    required this.text,
    required this.serial,
    this.onDone,
  });

  final String text;
  final int serial;

  /// Called once the toast has faded out.
  final VoidCallback? onDone;

  @override
  State<AmToast> createState() => _AmToastState();
}

class _AmToastState extends State<AmToast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..forward();

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone?.call();
    });
  }

  @override
  void didUpdateWidget(AmToast old) {
    super.didUpdateWidget(old);
    if (old.serial != widget.serial) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      final ms = _c.value * 1500;
      if (_c.isCompleted) return const SizedBox.shrink();
      return Opacity(
        opacity: ms <= 1000 ? 1 : 1 - (ms - 1000) / 500,
        child: child,
      );
    },
    child: Semantics(
      liveRegion: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 100),
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
        decoration: BoxDecoration(
          color: const Color(0xff767a88),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          widget.text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 15,
            color: AmColors.w1,
            decoration: TextDecoration.none,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    ),
  );
}

const _toastChannel = MethodChannel('motive/media');
OverlayEntry? _shownToast;

/// A short message outside the editor: Android's own toast, as AM shows them; elsewhere AM's
/// [AmToast] near the bottom of the screen.
void showAmToast(BuildContext context, String text) {
  if (Platform.isAndroid) {
    _toastChannel.invokeMethod('toast', text).catchError((Object _) {});
    return;
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _shownToast?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 16,
      right: 16,
      bottom: 64,
      child: IgnorePointer(
        child: Center(
          child: AmToast(
            text: text,
            serial: 0,
            onDone: () {
              if (_shownToast == entry) _shownToast = null;
              if (entry.mounted) entry.remove();
            },
          ),
        ),
      ),
    ),
  );
  _shownToast = entry;
  overlay.insert(entry);
}
