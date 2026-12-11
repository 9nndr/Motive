// Alight Motion's own look: its palette (res/values/colors.xml of AM 5.0.273) and its icons,
// which tools/am_icons.py converts from the APK into assets/am/icons/.
import 'package:flutter/material.dart';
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
