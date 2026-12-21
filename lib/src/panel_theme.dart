// The controller may still use the SDK's original Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as sdk;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show AnimatedTheme, MaterialApp, Theme;

/// Read only the controller's app theme. AnimatedTheme.data is the target,
/// so an intermediate animation color is never saved as the project accent.
class PanelTheme {
  WeakReference<Element>? _theme;
  bool _waitingForFrame = false;

  String? primaryColor(BuildContext root) {
    var element = _theme?.target;
    if (element == null || !element.mounted) {
      if (_waitingForFrame) return null;
      element = _findTheme(root);
      if (element == null) {
        // An app can start without a theme and mount MaterialApp later.
        _waitingForFrame = true;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _waitingForFrame = false,
        );
        return null;
      }
      _theme = WeakReference(element);
    }
    final color = _primary(element);
    if (color == null || color.a == 0) return null;
    final rgb = color.toARGB32() & 0xffffff;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  Element? _findTheme(BuildContext root) {
    // Search only the app shell, never the routes' individual themes.
    final queue = <Element>[];
    void enqueue(Element child) {
      if (queue.length < 128) queue.add(child);
    }

    root.visitChildElements(enqueue);
    for (var i = 0; i < queue.length; i++) {
      final node = queue[i];
      final widget = node.widget;
      if (widget is AnimatedTheme ||
          widget is Theme ||
          widget is sdk.AnimatedTheme ||
          widget is sdk.Theme) {
        return node;
      }
      if (widget is! Navigator) node.visitChildren(enqueue);
    }
    return null;
  }

  // MaterialApp installs ThemeData() even without a configured theme. Only
  // accept an explicit theme selected for the controller's current mode.
  Color? _primary(Element element) {
    switch (element.widget) {
      case AnimatedTheme(:final data) || Theme(:final data):
        final app = element.findAncestorWidgetOfExactType<MaterialApp>();
        if (app != null &&
            !identical(data, app.theme) &&
            !identical(data, app.darkTheme) &&
            !identical(data, app.highContrastTheme) &&
            !identical(data, app.highContrastDarkTheme)) {
          return null;
        }
        return data.colorScheme.primary;
      case sdk.AnimatedTheme(:final data) || sdk.Theme(:final data):
        final app = element.findAncestorWidgetOfExactType<sdk.MaterialApp>();
        if (app != null &&
            !identical(data, app.theme) &&
            !identical(data, app.darkTheme) &&
            !identical(data, app.highContrastTheme) &&
            !identical(data, app.highContrastDarkTheme)) {
          return null;
        }
        return data.colorScheme.primary;
      default:
        return null;
    }
  }
}
