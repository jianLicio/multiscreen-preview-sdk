import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Logical height and layout of the docked IME. The preview only paints keys.
typedef PanelKeyboard = ({double height, TextInputType type});

EditableTextState? get focusedPanelEditor => FocusManager
    .instance
    .primaryFocus
    ?.context
    ?.findAncestorStateOfType<EditableTextState>();

PanelKeyboard? devicePanelKeyboard(ui.FlutterView device) {
  if (device.viewInsets.bottom <= 0 || device.physicalSize.height <= 0) {
    return null;
  }
  return (
    height: device.viewInsets.bottom / device.devicePixelRatio,
    type: focusedPanelEditor?.widget.keyboardType ?? TextInputType.text,
  );
}

void paintPanelKeyboard(
  Canvas canvas,
  Size size,
  PanelKeyboard keyboard, {
  required bool dark,
  bool showGestureHandle = true,
}) {
  final type = keyboard.type;
  final numeric =
      type.index == TextInputType.number.index ||
      type == TextInputType.phone ||
      type == TextInputType.datetime;
  final rows = numeric
      ? [
          const ['1', '2', '3'],
          const ['4', '5', '6'],
          const ['7', '8', '9'],
          [
            if (type == TextInputType.phone)
              '+'
            else if (type.decimal == true)
              '.'
            else if (type.signed == true)
              '−'
            else
              '',
            '0',
            '⌫',
          ],
        ]
      : [
          'qwertyuiop'.split(''),
          'asdfghjkl'.split(''),
          ['⇧', ...'zxcvbnm'.split(''), '⌫'],
          [
            '?123',
            type == TextInputType.emailAddress ? '@' : ',',
            ' ',
            '.',
            '↵',
          ],
        ];
  final height = keyboard.height;
  final top = size.height - height;
  final background = dark ? const Color(0xff292b30) : const Color(0xffe1e3eb);
  final keyColor = dark ? const Color(0xff42454d) : const Color(0xffffffff);
  final ink = dark ? const Color(0xfff0f1f7) : const Color(0xff202129);
  final paint = Paint()..color = background;
  canvas.drawRect(Rect.fromLTWH(0, top, size.width, height), paint);

  final padding = math.min(4.0, height * 0.03);
  final bottomStrip = showGestureHandle ? math.min(20.0, height * 0.08) : 0.0;
  final rowHeight = (height - 2 * padding - bottomStrip) / rows.length;
  for (final (index, row) in rows.indexed) {
    final indent = !numeric && index == 1 ? size.width * 0.05 : 0.0;
    final units = row.length + (row.contains(' ') ? 4 : 0);
    final unit = (size.width - 2 * (padding + indent)) / units;
    var x = padding + indent;
    for (final key in row) {
      final width = key == ' ' ? unit * 5 : unit;
      final bounds = Rect.fromLTWH(
        x,
        top + padding + index * rowHeight,
        width,
        rowHeight,
      ).deflate(math.min(2.0, math.min(width, rowHeight) * 0.08));
      x += width;
      if (key.isEmpty) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(5)),
        paint..color = keyColor,
      );
      if (key == ' ') continue;
      final fontSize = math.min(
        20.0,
        math.min(bounds.height * 0.55, bounds.width * 1.25 / key.length),
      );
      final style = ui.ParagraphStyle(
        textAlign: TextAlign.center,
        fontSize: fontSize,
        fontFamily: 'Roboto',
        maxLines: 1,
      );
      final label = ui.ParagraphBuilder(style)
        ..pushStyle(ui.TextStyle(color: ink))
        ..addText(key);
      final text = label.build()
        ..layout(ui.ParagraphConstraints(width: bounds.width));
      canvas.drawParagraph(
        text,
        Offset(bounds.left, bounds.center.dy - text.height / 2),
      );
      text.dispose();
    }
  }
  if (!showGestureHandle) return;
  final handle = Rect.fromCenter(
    center: Offset(size.width / 2, size.height - bottomStrip / 2),
    width: math.min(100, size.width * 0.28),
    height: math.min(4, bottomStrip * 0.25),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(handle, const Radius.circular(3)),
    paint..color = ink,
  );
}
