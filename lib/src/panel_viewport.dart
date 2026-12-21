import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show ThemeMode, kThemeAnimationDuration;
import 'package:multiscreen_preview/src/panel_keyboard.dart';
import 'package:multiscreen_preview/src/panel_motion.dart';
import 'package:multiscreen_preview/src/panel_artwork.dart';

/// Only the session-panel binding inserts this scope. A null size means the
/// physical display is being painted with its own settings.
class PanelViewport extends InheritedWidget {
  const PanelViewport({
    required this.size,
    this.textScaler,
    this.motion,
    this.scrollOffsets = const {},
    required super.child,
    super.key,
  });

  final Size? size;
  final TextScaler? textScaler;
  final PanelMotion? motion;
  final Map<String, double> scrollOffsets;

  static Widget browserImage(String asset, Widget image) => Builder(
    builder: (context) {
      if (maybeOf(context)?.motion?.playsInBrowser(context) != true ||
          !TickerMode.valuesOf(context).enabled) {
        return image;
      }
      return PanelArtwork({'asset': asset}, child: image);
    },
  );

  static PanelViewport? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PanelViewport>();

  /// The projection supplies its own platform brightness and captures one frame.
  static ({ThemeMode mode, Duration animationDuration}) resolveTheme(
    BuildContext context,
    ThemeMode deviceMode,
  ) {
    final panel = maybeOf(context);
    return (
      mode: panel?.size == null ? deviceMode : ThemeMode.system,
      animationDuration: panel == null
          ? kThemeAnimationDuration
          : Duration.zero,
    );
  }

  static Size displaySizeOf(BuildContext context) {
    final simulated = maybeOf(context)?.size;
    if (simulated != null) return simulated;
    final display = View.of(context).display;
    return display.size / display.devicePixelRatio;
  }

  @override
  bool updateShouldNotify(PanelViewport oldWidget) =>
      oldWidget.size != size ||
      oldWidget.textScaler != textScaler ||
      oldWidget.motion != motion ||
      oldWidget.scrollOffsets != scrollOffsets;
}

typedef PanelProfile = ({
  int width,
  int height,
  bool dark,
  TextScaler? textScaler,
  bool fold,
  Rect? hinge,
  bool? mobileBar,
  PanelKeyboard? keyboard,
});

class PanelProjection {
  const PanelProjection({
    required this.view,
    required this.motion,
    this.navigationBar = false,
    this.scrollOffsets = const {},
  });

  final PanelProfile view;
  final PanelMotion motion;
  final bool navigationBar;
  final Map<String, double> scrollOffsets;
}

class PanelSurface extends StatelessWidget {
  static const statusBarHeight = 24.0;
  static const navigationBarHeight = 48.0;

  /// Use the projected orientation even when the controller is rotated differently.
  static EdgeInsets navigationBarInsets(Size size, {bool enabled = true}) {
    if (!enabled) return EdgeInsets.zero;
    return size.width > size.height
        ? const EdgeInsets.only(right: navigationBarHeight)
        : const EdgeInsets.only(bottom: navigationBarHeight);
  }

  const PanelSurface({
    required this.profile,
    required this.boundary,
    required this.child,
    super.key,
  });

  final ValueNotifier<PanelProjection?> profile;
  final GlobalKey boundary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final system = MediaQuery.of(context);
    return ValueListenableBuilder(
      valueListenable: profile,
      child: child,
      builder: (context, projection, child) {
        final view = projection?.view;
        final size = view == null
            ? system.size
            : Size(view.width.toDouble(), view.height.toDouble());
        final fold = <ui.DisplayFeature>[];
        final mobile = view?.mobileBar;
        final top = mobile == true ? statusBarHeight : 0.0;
        final navigation = mobile == true && projection!.navigationBar;
        final bar = navigationBarInsets(size, enabled: navigation);
        final keyboard = view?.keyboard;
        final simulatedPadding = mobile == false
            ? EdgeInsets.zero
            : system.padding.copyWith(
                top: (top - system.viewInsets.top).clamp(0.0, top),
                right: bar.right,
                bottom: keyboard == null ? bar.bottom : 0.0,
              );
        if (view?.fold == true) {
          final vertical = size.height >= size.width;
          fold.add(
            ui.DisplayFeature(
              bounds:
                  view!.hinge ??
                  (vertical
                      ? Rect.fromLTWH(size.width / 2 - 2, 0, 4, size.height)
                      : Rect.fromLTWH(0, size.height / 2 - 2, size.width, 4)),
              type: ui.DisplayFeatureType.hinge,
              state: ui.DisplayFeatureState.postureFlat,
            ),
          );
        }
        return FittedBox(
          fit: BoxFit.contain,
          child: SizedBox.fromSize(
            size: size,
            child: RepaintBoundary(
              key: boundary,
              child: PanelViewport(
                size: view == null ? null : size,
                textScaler: view?.textScaler,
                motion: projection?.motion,
                scrollOffsets: projection?.scrollOffsets ?? const {},
                child: MediaQuery(
                  data: view == null
                      ? system
                      : system.copyWith(
                          size: size,
                          textScaler: view.textScaler,
                          viewInsets: mobile == null
                              ? system.viewInsets
                              : system.viewInsets.copyWith(
                                  bottom: keyboard == null
                                      ? 0
                                      : keyboard.height + bar.bottom,
                                ),
                          systemGestureInsets: navigation
                              ? EdgeInsets.zero
                              : system.systemGestureInsets,
                          padding: mobile == null
                              ? system.padding
                              : simulatedPadding,
                          viewPadding: mobile == null
                              ? system.viewPadding
                              : mobile
                              ? system.viewPadding.copyWith(
                                  top: top,
                                  right: bar.right,
                                  bottom: bar.bottom,
                                )
                              : EdgeInsets.zero,
                          platformBrightness: view.dark
                              ? Brightness.dark
                              : Brightness.light,
                          displayFeatures: fold,
                        ),
                  child: child!,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
