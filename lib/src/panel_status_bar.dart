import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:multiscreen_preview/src/panel_viewport.dart';

/// Draws the Android-owned strip in the projected image's logical coordinates.
/// The nearest painted annotation wins, just as it does on Flutter's RenderView.
void paintPanelStatusBar(
  Canvas canvas,
  RenderRepaintBoundary box,
  bool dark, {
  double rightInset = 0,
}) {
  const height = PanelSurface.statusBarHeight;
  final width = box.size.width - rightInset;
  final layer = box.debugLayer! as OffsetLayer;
  final style = layer.find<SystemUiOverlayStyle>(
    layer.offset + Offset(width / 2, height / 2),
  );
  final background = style?.statusBarColor;
  if (background != null) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = background,
    );
  }
  final brightness =
      style?.statusBarIconBrightness ??
      (dark ? Brightness.light : Brightness.dark);
  final ink = brightness == Brightness.light
      ? const Color(0xffffffff)
      : const Color(0xff161616);
  final paint = Paint()..color = ink;
  final clock =
      ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 14, fontFamily: 'Roboto'))
        ..pushStyle(ui.TextStyle(color: ink, fontWeight: FontWeight.w500))
        ..addText('12:00');
  final paragraph = clock.build()
    ..layout(const ui.ParagraphConstraints(width: 56));
  canvas.drawParagraph(paragraph, Offset(9, (height - paragraph.height) / 2));
  paragraph.dispose();
  // Filled Wi-Fi fan, full cellular signal and a full battery.
  canvas.drawPath(
    Path()
      ..moveTo(width - 59, 8)
      ..quadraticBezierTo(width - 51, 2, width - 43, 8)
      ..lineTo(width - 51, 18)
      ..close(),
    paint,
  );
  canvas.drawPath(
    Path()
      ..moveTo(width - 41, 18)
      ..lineTo(width - 29, 6)
      ..lineTo(width - 29, 18)
      ..close(),
    paint,
  );
  canvas.drawRRect(
    RRect.fromLTRBR(width - 22, 6, width - 13, 19, const Radius.circular(1.5)),
    paint,
  );
  canvas.drawRect(Rect.fromLTWH(width - 20, 4, 5, 3), paint);
}

/// Sample the projected route, even if the controller uses gesture navigation.
/// Prefer the annotation at the bar itself over the AppBar's annotation.
void paintPanelNavigationBar(
  Canvas canvas,
  RenderRepaintBoundary box,
  bool dark,
  SystemUiOverlayStyle? fallback,
) {
  final size = box.size;
  final bar = PanelSurface.navigationBarInsets(size);
  final vertical = bar.right > 0;
  final content = bar.deflateSize(size);
  final bounds = vertical
      ? Rect.fromLTWH(content.width, 0, bar.right, size.height)
      : Rect.fromLTWH(0, content.height, size.width, bar.bottom);
  final center = bounds.center;
  final layer = box.debugLayer! as OffsetLayer;
  final style =
      layer.find<SystemUiOverlayStyle>(layer.offset + center) ??
      layer.find<SystemUiOverlayStyle>(
        layer.offset +
            Offset(content.width / 2, PanelSurface.statusBarHeight / 2),
      ) ??
      fallback;
  final background = style?.systemNavigationBarColor;
  final lightIcons = style?.systemNavigationBarIconBrightness != null
      ? style!.systemNavigationBarIconBrightness == Brightness.light
      : background != null && background.a > 0.5
      ? background.computeLuminance() < 0.18
      : dark;
  final paint = Paint();
  // Transparent bars reveal the app behind them. Approximate Android's
  // contrast scrim only when the app explicitly requests it.
  final surface =
      background ??
      (lightIcons ? const Color(0xff161616) : const Color(0xfff5f5f5));
  if (surface.a == 0 && style?.systemNavigationBarContrastEnforced == true) {
    paint.color = lightIcons
        ? const Color(0x99000000)
        : const Color(0x99ffffff);
  } else {
    paint.color = surface;
  }
  canvas.drawRect(bounds, paint);
  if (style?.systemNavigationBarDividerColor case final divider?) {
    final line = vertical
        ? Rect.fromLTWH(bounds.left, 0, 1, bounds.height)
        : Rect.fromLTWH(0, bounds.top, bounds.width, 1);
    canvas.drawRect(line, paint..color = divider);
  }

  // Back stays left-facing, below Home when the buttons stack vertically.
  final spacing = math.min(144.0, bounds.longestSide / 3);
  final backOffset = vertical ? Offset(0, spacing) : Offset(-spacing, 0);
  final back = Path()
    ..moveTo(-7, -1.3)
    ..quadraticBezierTo(-9, 0, -7, 1.3)
    ..lineTo(4, 7.7)
    ..quadraticBezierTo(6, 8.8, 6, 6.5)
    ..lineTo(6, -6.5)
    ..quadraticBezierTo(6, -8.8, 4, -7.7)
    ..close();
  final icons = Path()
    ..fillType = PathFillType.evenOdd
    ..addPath(back, center + backOffset)
    ..addOval(Rect.fromCircle(center: center, radius: 10))
    ..addOval(Rect.fromCircle(center: center, radius: 8.25))
    ..addOval(Rect.fromCircle(center: center, radius: 6.5))
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center - backOffset, width: 14, height: 14),
        const Radius.circular(1.75),
      ),
    );
  paint.color = lightIcons ? const Color(0xffffffff) : const Color(0xff161616);
  canvas.drawPath(icons, paint);
}
