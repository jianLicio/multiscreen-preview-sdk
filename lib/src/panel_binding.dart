import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show FrameCallback;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart' show Drawer;
import 'package:multiscreen_preview/src/semantic_target.dart';
import 'package:multiscreen_preview/src/panel_artwork.dart';
import 'package:multiscreen_preview/src/panel_keyboard.dart';
import 'package:multiscreen_preview/src/panel_motion.dart';
import 'package:multiscreen_preview/src/panel_scroll_anchor.dart';
import 'package:multiscreen_preview/src/panel_status_bar.dart';
import 'package:multiscreen_preview/src/panel_theme.dart';
import 'package:multiscreen_preview/src/panel_viewport.dart';
import 'package:multiscreen_preview/src/panel_web_view.dart';

// A projection can also schedule work asynchronously, for example when an
// image finishes decoding after the controller layout has been restored.
// Expire the tag when the capture finishes so long-lived listeners and
// timers created during a build don't hide future application animations.
class _CaptureScope {
  bool _active = true;

  static bool get active =>
      (Zone.current[_CaptureScope] as _CaptureScope?)?._active ?? false;

  static Future<T> run<T>(Future<T> Function() capture) async {
    final scope = _CaptureScope();
    try {
      return await runZoned(capture, zoneValues: {_CaptureScope: scope});
    } finally {
      scope._active = false;
    }
  }
}

// A multi-frame codec schedules both decoding and duration checks. Tag the
// loader so the binding can distinguish its callbacks from application ticks.
// Never pause the codec or change the controller's frame scheduling.
class _ImageClock {
  _ImageClock(this.asset);
  final String asset;
  FrameCallback? callback;

  T run<T>(T Function() action) =>
      runZoned(action, zoneValues: {_ImageClock: this});
}

class _PanelImageCache extends ImageCache {
  static final _animated = RegExp(r'\.(webp|gif)$', caseSensitive: false);

  @override
  ImageStreamCompleter? putIfAbsent(
    Object key,
    ImageStreamCompleter Function() loader, {
    ImageErrorListener? onError,
  }) {
    if (key is AssetBundleImageKey && _animated.hasMatch(key.name)) {
      return super.putIfAbsent(
        key,
        () => _ImageClock(key.name).run(loader),
        onError: onError,
      );
    }
    return super.putIfAbsent(key, loader, onError: onError);
  }
}

class SessionPanelBinding extends WidgetsFlutterBinding {
  late final panel = createPanel();
  int _localTicks = 0;
  bool _inProjectionTick = false;

  @override
  ImageCache createImageCache() =>
      kDebugMode ? _PanelImageCache() : super.createImageCache();

  String get serviceExtension => 'ext.multiscreen_preview.sessionPanel';
  SessionPanel createPanel() => SessionPanel(this);

  @override
  Widget wrapWithDefaultView(Widget rootWidget) => super.wrapWithDefaultView(
    PanelSurface(
      profile: panel.profile,
      boundary: panel.boundary,
      child: rootWidget,
    ),
  );

  @override
  void initServiceExtensions() {
    super.initServiceExtensions();
    if (!kDebugMode) return;
    developer.registerExtension(serviceExtension, (_, params) async {
      try {
        final args = jsonDecode(params['request']!) as Map<String, dynamic>;
        final result = await panel.handle(args);
        return developer.ServiceExtensionResponse.result(jsonEncode(result));
      } catch (_) {
        // Exception messages can contain form data. Only report a status.
        return developer.ServiceExtensionResponse.result(
          '{"status":"unavailable"}',
        );
      }
    });
  }

  @override
  void dispatchEvent(PointerEvent event, HitTestResult? hitTestResult) {
    if (event is PointerDownEvent) panel.invalidate();
    super.dispatchEvent(event, hitTestResult);
  }

  @override
  int scheduleFrameCallback(
    FrameCallback callback, {
    bool rescheduling = false,
    bool scheduleNewFrame = true,
  }) {
    final clock = Zone.current[_ImageClock] as _ImageClock?;
    // Only follow the same codec callback. Other tickers started by listeners
    // (e.g. a fade-in or navigation) still request fresh snapshots.
    if (clock != null && (clock.callback ??= callback) == callback) {
      return super.scheduleFrameCallback(
        (time) {
          if (panel._browserImages.contains(clock.asset)) _localTicks++;
          clock.run(() => callback(time));
        },
        rescheduling: rescheduling,
        scheduleNewFrame: scheduleNewFrame,
      );
    }
    // LayoutBuilder and implicit transitions can request frames while the
    // projection is mounted or being restored. Let Flutter run them normally,
    // but don't let their ticks trigger another capture of every profile.
    final fromProjection =
        _CaptureScope.active || (rescheduling && _inProjectionTick);

    void projectionTick(Duration timeStamp) {
      _localTicks++;
      _inProjectionTick = true;
      try {
        callback(timeStamp);
      } finally {
        _inProjectionTick = false;
      }
    }

    return super.scheduleFrameCallback(
      fromProjection ? projectionTick : callback,
      rescheduling: rescheduling,
      scheduleNewFrame: scheduleNewFrame,
    );
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    final scheduled = transientCallbackCount;
    _localTicks = 0;
    super.handleBeginFrame(rawTimeStamp);
    final callbacks = scheduled - _localTicks;
    if (callbacks > 0) panel.onAnimationFrame(callbackCount: callbacks);
  }

  @override
  Future<void> performReassemble() async {
    await super.performReassemble();
    panel.onApplicationChange();
  }
}

// Keep the public PanelProfile record compatible with existing app adapters.
typedef _PanelScreen = ({PanelProfile view, bool navigationBar});

class SessionPanel {
  SessionPanel(
    this.binding, {
    this.orientation,
    this.artworkAssets = const {},
    this.independentArtwork = const {},
  }) {
    orientation?.setMethodCallHandler((call) async {
      if (_accessibility != null &&
          call.method == 'axis' &&
          call.arguments is bool) {
        await _rotate(call.arguments as bool);
      }
    });
  }
  final Map<String, String> artworkAssets;

  /// Browser asset names whose repeating controller only drives the artwork.
  /// Leave out clocks shared with other UI, such as a progress label.
  final Set<String> independentArtwork;
  final WidgetsBinding binding;
  final MethodChannel? orientation;
  final profile = ValueNotifier<PanelProjection?>(null);
  final _clock = Stopwatch()..start();
  final _effectStarts = <PanelProfile, Map<Object, Duration>>{};
  // Intersection across all projected views for this revision. If any view
  // needs the raster version, continue sampling the physical image stream.
  final _browserImages = <String>{};
  bool _sampledImages = false;
  int _motionFrame = 0;
  Duration? _lastMotion;
  WeakReference<AnimationController>? _browserLoop;
  bool _needsFlutterTicks = false;
  Duration? _loopElapsed;
  final boundary = GlobalKey();
  final _theme = PanelTheme();
  final _semantics = SyncSemantics();
  final _webViews = PanelWebViewFrames();
  final _images = <(_PanelScreen, int, bool, String), Map<String, Object?>>{};
  final _session = math.Random.secure().nextInt(1 << 30);
  SemanticsHandle? _accessibility;
  int _revision = 0;
  int _serial = 0;
  int? _digest;
  bool _busy = false;
  bool _openingGallery = false;
  bool? _orientation;
  Timer? _idle;
  bool _rotated = false;
  bool _awaitingStateFrame = false;

  void invalidate() {
    _revision++;
    _images.clear();
    _browserImages.clear();
    _sampledImages = false;
    _browserLoop = null;
    _needsFlutterTicks = false;
    _loopElapsed = null;
  }

  void onAnimationFrame({int callbackCount = 0}) {
    if (_accessibility == null) return;
    // Only skip a frame if the sole callback actually advanced the exported
    // clock. Drags, route transitions and other tickers still need snapshots.
    final elapsed = _browserLoop?.target?.lastElapsedDuration;
    final advanced = elapsed != null && elapsed != _loopElapsed;
    _loopElapsed = elapsed;
    if (callbackCount == 1 && advanced) return;
    _motionFrame++;
    _lastMotion = _clock.elapsed;
  }

  void onApplicationChange() {
    if (_accessibility == null) return;
    invalidate();
    if (_awaitingStateFrame) return;
    _awaitingStateFrame = true;
    binding.addPostFrameCallback((_) {
      _awaitingStateFrame = false;
      invalidate();
    });
    binding.scheduleFrame();
  }

  Future<void> _rotate(bool landscape) async {
    _rotated = true;
    await SystemChrome.setPreferredOrientations(
      landscape
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
    );
  }

  Future<void> disconnect() async {
    _idle?.cancel();
    invalidate();
    _webViews.clear();
    _effectStarts.clear();
    _lastMotion = null;
    _accessibility?.dispose();
    _accessibility = null;
    await orientation?.invokeMethod<void>('observe', false);
    if (_rotated) {
      _rotated = false;
      await SystemChrome.setPreferredOrientations([]);
    }
  }

  // This is the applied style, before any synchronous theme changes requested
  // while rendering a virtual screen.
  // ignore: invalid_use_of_visible_for_testing_member
  SystemUiOverlayStyle? get _controllerStyle => SystemChrome.latestStyle;

  void _checkState(ui.FlutterView device, PanelKeyboard? keyboard) {
    final nodes = _semantics.elements();
    final size = device.physicalSize;
    final hash = Object.hash(
      size,
      keyboard,
      _controllerStyle,
      binding.platformDispatcher.accessibilityFeatures.disableAnimations,
      Object.hashAll(
        nodes.map((element) {
          final data = element.node.getSemanticsData();
          // Editable values are only hashed on the authority and never serialized.
          return Object.hash(
            data.identifier,
            data.label,
            data.value,
            data.hint,
            data.actions,
            data.flagsCollection,
            element.bounds,
          );
        }),
      ),
    );
    if (hash != _digest) invalidate();
    _digest = hash;
    _orientation = size.width > size.height;
  }

  String? get _galleryView {
    final source = _webViews.gallery;
    return source == null ? null : '$_session/${identityHashCode(source)}';
  }

  void _watchForDisconnect() {
    _idle?.cancel();
    if (!_openingGallery) {
      _idle = Timer(const Duration(seconds: 20), () => unawaited(disconnect()));
    }
  }

  Future<Map<String, Object?>> _openGallery(Object? view) async {
    final source = _webViews.gallery;
    if (source == null || view != _galleryView) return {'status': 'stale'};
    if (_openingGallery) return {'status': 'busy'};
    _openingGallery = true;
    _idle?.cancel();
    try {
      final uri = await source.createGalleryAccess!().timeout(
        const Duration(seconds: 60),
      );
      if (uri == null ||
          source != _webViews.gallery ||
          binding.lifecycleState != AppLifecycleState.resumed) {
        return {'status': 'stale'};
      }
      return {'status': 'ok', 'url': uri.toString()};
    } finally {
      _openingGallery = false;
      if (_accessibility != null) _watchForDisconnect();
    }
  }

  Future<Map<String, Object?>> handle(Map<String, dynamic> args) async {
    if (args['op'] == 'stop') {
      await disconnect();
      return {'status': 'ok'};
    }
    if (binding.lifecycleState != AppLifecycleState.resumed ||
        boundary.currentContext == null) {
      invalidate();
      _webViews.clear();
      return {'status': 'inactive'};
    }
    // Opening a browser tab does not use the renderer. A frame being encoded
    // for another profile must not swallow the user's click.
    if (args['op'] == 'openGallery') return _openGallery(args['view']);
    if (_awaitingStateFrame) return {'status': 'busy'};
    if (_busy) return {'status': 'busy'};
    _watchForDisconnect();
    _busy = true;
    try {
      if (_accessibility == null) {
        _accessibility = binding.ensureSemantics();
        if (orientation != null) {
          await orientation!.invokeMethod<void>('observe', true);
        }
        await binding.endOfFrame;
      }
      if (args['op'] == 'state' || args['op'] == 'frame') {
        final previous = _webViews.mirroredSurface;
        if (await _webViews.refresh(_clock.elapsed)) {
          if (previous == null || previous != _webViews.mirroredSurface) {
            invalidate();
          } else {
            // Moving web content can change while several profiles are being
            // rendered. Finish their current batch, then sample the new pixels.
            _images.clear();
            _motionFrame++;
          }
        }
        if (binding.lifecycleState != AppLifecycleState.resumed) {
          _webViews.clear();
          invalidate();
          return {'status': 'inactive'};
        }
      }
      final device = binding.platformDispatcher.implicitView!;
      final keyboard = devicePanelKeyboard(device);
      _checkState(device, keyboard);
      switch (args['op']) {
        case 'state':
          return {
            'status': 'ok',
            'revision': '$_session/$_revision',
            'landscape': _orientation,
            if (profile.value == null)
              'primaryColor': ?_theme.primaryColor(boundary.currentContext!),
            if (_webViews.mirroredSurface != null) 'mirroringWebView': true,
            'galleryView': ?_galleryView,
            if (_webViews.publicPage case final uri?)
              'publicPage': uri.toString(),
            'motionFrame': _motionFrame,
            'animating':
                _lastMotion != null &&
                _clock.elapsed - _lastMotion! <
                    const Duration(milliseconds: 250),
          };
        case 'frame':
          final width = args['width'] as int;
          final height = args['height'] as int;
          if (width < 120 || height < 120 || width > 4096 || height > 4096) {
            return {'status': 'invalid'};
          }
          final fontSize = args['fontSize'];
          final scale = const {
            'small': 0.9,
            'medium': 1.0,
            'large': 1.15,
          }[fontSize];
          if (fontSize != null && scale == null) return {'status': 'invalid'};
          final mobile = args['mobileBar'] as bool?;
          final navigation = mobile == true && args['navigationBar'] == true;
          PanelKeyboard? projectedKeyboard;
          if (mobile == true && keyboard != null) {
            final deviceHeight =
                device.physicalSize.height / device.devicePixelRatio;
            // Android's IME inset includes the controller's bottom system area.
            // Only a bottom bar reduces the height available to the keys.
            final hostBar = navigation
                ? device.viewPadding.bottom / device.devicePixelRatio
                : 0.0;
            final bar = PanelSurface.navigationBarInsets(
              Size(width.toDouble(), height.toDouble()),
              enabled: navigation,
            );
            final available =
                height - PanelSurface.statusBarHeight - bar.bottom;
            final keys =
                (keyboard.height - hostBar) *
                math.min(1.0, height / deviceHeight);
            if (keys > 0) {
              projectedKeyboard = (
                height: math.min(keys, available),
                type: keyboard.type,
              );
            }
          }
          final view = (
            width: width,
            height: height,
            dark: args['dark'] == true,
            textScaler: scale == null ? null : TextScaler.linear(scale),
            fold: args['fold'] == true,
            hinge: _hinge(args['hinge'], width, height),
            mobileBar: mobile,
            keyboard: projectedKeyboard,
          );
          final screen = (view: view, navigationBar: navigation);
          final rasterWidth = args['rasterWidth'] ?? width;
          if (rasterWidth is! int || rasterWidth < 1 || rasterWidth > width) {
            return {'status': 'invalid'};
          }
          final playback = args['browserPlayback'] == true;
          final offsets = <String, double>{};
          final requested = args['scrollOffsets'];
          if (requested != null) {
            if (requested is! Map || requested.length > 32) {
              return {'status': 'invalid'};
            }
            for (final entry in requested.entries) {
              final id = entry.key;
              final value = entry.value;
              if (id is! String ||
                  int.tryParse(id) == null ||
                  value is! num ||
                  !value.isFinite ||
                  value < 0) {
                return {'status': 'invalid'};
              }
              offsets[id] = value.toDouble();
            }
          }
          final pixels =
              _images[(screen, rasterWidth, playback, jsonEncode(offsets))];
          if (pixels != null && args['fresh'] != true) {
            if (pixels['frame'] == args['known']) return {'status': 'same'};
            return pixels;
          }
          final result = await _CaptureScope.run(
            () => _capture(
              screen,
              rasterWidth,
              playback,
              offsets,
              animatedAssets: args['animatedAssets'] as Map? ?? const {},
            ),
          );
          // An unrelated phone ticker can request a fresh sample. The browser
          // already has both images and is playing these same timelines.
          if (pixels != null &&
              result['foreground'] != null &&
              pixels['animating'] == false &&
              result['animating'] == false &&
              result['image'] == pixels['image'] &&
              result['foreground'] == pixels['foreground'] &&
              jsonEncode(result['scrollRegions']) ==
                  jsonEncode(pixels['scrollRegions']) &&
              jsonEncode(result['effects']) == jsonEncode(pixels['effects'])) {
            result['frame'] = pixels['frame'];
            if (args['known'] == pixels['frame']) return {'status': 'same'};
          }
          return result;
        case 'rotate':
          final landscape = args['landscape'] as bool;
          await _rotate(landscape);
          return {'status': 'ok'};
        default:
          return {'status': 'invalid'};
      }
    } finally {
      _busy = false;
    }
  }

  // Relayout the mounted Navigator and page state synchronously. Only normal
  // Flutter frames reach the Android display. Never mount a second app, pump
  // the scheduler, or run post-frame callbacks for a projected viewport.
  T _inView<T>(
    PanelProjection projection,
    T Function(RenderRepaintBoundary) callback,
  ) {
    // LayoutBuilder defers dirty descendants to the next frame while the
    // scheduler is idle. Flush its build scopes now, even for a projection
    // whose constraints exactly match the controller's.
    void scheduleBuilders(RenderObject node) {
      if (node is RenderAbstractLayoutBuilderMixin) {
        node.scheduleLayoutCallback();
      }
      node.visitChildren(scheduleBuilders);
    }

    void layout(PanelProjection? config) {
      profile.value = config;
      binding.buildOwner!.buildScope(binding.rootElement!);
      scheduleBuilders(boundary.currentContext!.findRenderObject()!);
      final owner = binding.rootPipelineOwner;
      owner.flushLayout();
      owner.flushCompositingBits();
      owner.flushPaint();
      // The browser consumes the rendered image, not Android's accessibility
      // tree. Only publish semantics for the restored controller.
      if (config == null) owner.flushSemantics();
    }

    final restoreSelection = _prepareEditorForProjection(projection.view);
    // Theme builders can set SystemChrome both on projection and on restore.
    // Flutter coalesces these requests in a microtask. Keep the style of the
    // last visible frame (including its route's AnnotatedRegion) in that batch.
    final controllerStyle = _controllerStyle;
    try {
      layout(projection);
      return callback(
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary,
      );
    } finally {
      try {
        layout(null);
        // Dispose widgets used only by the projection before their queued scroll
        // metrics and asset callbacks can reach detached render objects.
        binding.buildOwner!.finalizeTree();
        restoreSelection?.call();
      } finally {
        if (controllerStyle != null) {
          SystemChrome.setSystemUIOverlayStyle(controllerStyle);
        }
      }
    }
  }

  VoidCallback? _prepareEditorForProjection(PanelProfile view) {
    final editor = focusedPanelEditor;
    if (editor == null) return null;
    final media = editor.context.getInheritedWidgetOfExactType<MediaQuery>();
    final landscape = view.width > view.height;
    if (media == null ||
        (media.data.orientation == Orientation.landscape) == landscape) {
      return null;
    }
    // EditableText removes overlay entries when its orientation changes.
    // A synchronous preview must remove them outside the build and restore
    // the phone's selection UI after restoring its layout.
    // ignore: invalid_use_of_visible_for_testing_member
    final overlay = editor.selectionOverlay;
    if (overlay == null) return null;
    final handles = overlay.handlesAreVisible;
    final toolbar = overlay.toolbarIsVisible;
    final spelling = overlay.spellCheckToolbarIsVisible;
    editor.hideToolbar();
    return () {
      if (!editor.mounted || !editor.widget.focusNode.hasFocus) return;
      // The adaptive layout may have replaced the editor's selection overlay.
      // ignore: invalid_use_of_visible_for_testing_member
      if (handles) editor.selectionOverlay?.showHandles();
      if (spelling) {
        editor.showSpellCheckSuggestionsToolbar();
      } else if (toolbar) {
        editor.showToolbar();
      }
    };
  }

  Rect? _hinge(Object? value, int width, int height) {
    if (value is! List ||
        value.length != 4 ||
        !value.every((n) => n is num && n.isFinite && n >= 0)) {
      return null;
    }
    final n = value.cast<num>();
    final rect = Rect.fromLTWH(
      n[0].toDouble(),
      n[1].toDouble(),
      n[2].toDouble(),
      n[3].toDouble(),
    );
    return rect.right <= width && rect.bottom <= height ? rect : null;
  }

  // A backdrop filter needs the artwork behind it as input to its shader.
  // Preserve Flutter's composite while such a layer is actually painted.
  bool _hasBackdropFilter(Layer? layer) {
    if (layer is BackdropFilterLayer) return true;
    if (layer is ContainerLayer) {
      for (
        var child = layer.firstChild;
        child != null;
        child = child.nextSibling
      ) {
        if (_hasBackdropFilter(child)) return true;
      }
    }
    return false;
  }

  Future<Map<String, Object?>> _capture(
    _PanelScreen screen,
    int rasterWidth,
    bool playback,
    Map<String, double> offsets, {
    bool drawerOnly = false,
    Map animatedAssets = const {},
  }) async {
    final (:view, :navigationBar) = screen;
    final revision = _revision;
    final motion = PanelMotion(
      _clock.elapsed,
      _effectStarts[view] ?? const {},
      browserPlayback: playback,
      drawerOnly: drawerOnly,
      assets: artworkAssets,
    );
    ui.Image? foreground;
    var needsFlutterComposite = false;
    var needsDrawerComposite = false;
    final effects = <Map<String, Object?>>[];
    final localImages = <String>{};
    final rasterImages = <String>{};
    AnimationController? browserLoop;
    final regions = <Map<String, Object?>>[];
    final loading = <Future<LottieComposition>>{};
    Future<bool> Function()? loadViewport;
    final projection = PanelProjection(
      view: view,
      navigationBar: navigationBar,
      motion: motion,
      scrollOffsets: offsets,
    );
    ui.Image? render() => _inView<ui.Image?>(projection, (box) {
      final artwork = <PanelArtworkBox>[];
      final images = ProjectedImages();
      localImages.clear();
      rasterImages.clear();
      var hasPageArtwork = false;
      var hasDrawerArtwork = false;
      var native = false;
      void inspect(Element element) {
        final region = PanelScrollAnchor.regionIn(element, box);
        if (region != null) regions.add(region);
        final widget = element.widget;
        if (widget is PanelWebView) {
          final surface = element.renderObject! as PanelWebViewBox;
          // Only the opted-in Flutter raster can be included in a frame.
          if (surface.current && !surface.ready) {
            loadViewport = _webViews.requestFor(surface);
            if (loadViewport == null) native = true;
            return;
          }
          final overflow = surface.scrollRegion(box);
          if (overflow != null) regions.add(overflow);
          return;
        }
        if (kDebugMode && animatedAssets.isNotEmpty && widget is RawImage) {
          final name = images.assetName(element);
          final placement = name != null && motion.playsInBrowser(element)
              ? images.add(element, box, animatedAssets[name])
              : null;
          if (name != null && animatedAssets.containsKey(name)) {
            (placement == null ? rasterImages : localImages).add(name);
          }
          if (placement != null) {
            effects.add(placement);
            if (element.findAncestorWidgetOfExactType<Drawer>() == null) {
              hasPageArtwork = true;
            } else {
              hasDrawerArtwork = true;
            }
          }
        }
        if (widget is PanelArtwork) {
          final layer = element.renderObject! as PanelArtworkBox;
          final placement = layer.placement(box);
          if (placement != null) {
            artwork.add(layer);
            effects.add(placement);
            if (widget.child
                case Lottie(controller: final AnimationController clock)
                when placement['repeat'] == true &&
                    independentArtwork.contains(placement['asset'])) {
              browserLoop = clock;
            }
            if (element.findAncestorWidgetOfExactType<Drawer>() == null) {
              hasPageArtwork = true;
            } else {
              hasDrawerArtwork = true;
            }
          }
        }
        // Join the load already started by Lottie.asset, including when the
        // same bundled artwork is used by several branches of the garden.
        if (widget is Lottie && widget.composition == null) {
          final provider = element
              .findAncestorWidgetOfExactType<LottieBuilder>()
              ?.lottie;
          if (provider is AssetLottie) {
            loading.add(provider.load(context: element));
          }
        }
        // Embedded provider surfaces and native system dialogs belong on the
        // physical device; their backing textures must never be exported.
        if (widget is AndroidView ||
            widget is PlatformViewLink ||
            widget is UiKitView ||
            widget is Texture) {
          native = true;
        }
        element.visitChildren(inspect);
      }

      boundary.currentContext!.visitChildElements(inspect);
      if (native) {
        loading.clear();
        loadViewport = null;
      }
      if (native || loading.isNotEmpty || loadViewport != null) return null;
      if (effects.isNotEmpty && _hasBackdropFilter(box.debugLayer)) {
        needsFlutterComposite = true;
        return null;
      }
      // A single foreground cutout cannot separate two animated surfaces.
      // Paint the page into the Flutter snapshot below the drawer's flowers.
      if (hasPageArtwork && hasDrawerArtwork) {
        needsDrawerComposite = true;
        return null;
      }
      final ratio = math.min(
        rasterWidth / box.size.width,
        math.min(
          1600 / box.size.longestSide,
          math.sqrt(1800000 / (box.size.width * box.size.height)),
        ),
      );
      ui.Image snapshot() {
        final raw = box.toImageSync(pixelRatio: ratio);
        if (view.mobileBar != true) return raw;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..drawImage(raw, Offset.zero, Paint());
        canvas.scale(ratio);
        final bar = PanelSurface.navigationBarInsets(
          box.size,
          enabled: navigationBar,
        );
        paintPanelStatusBar(canvas, box, view.dark, rightInset: bar.right);
        if (view.keyboard case final keyboard?) {
          paintPanelKeyboard(
            canvas,
            bar.deflateSize(box.size),
            keyboard,
            dark: view.dark,
            showGestureHandle: !navigationBar,
          );
        }
        if (navigationBar) {
          paintPanelNavigationBar(canvas, box, view.dark, _controllerStyle);
        }
        final picture = recorder.endRecording();
        try {
          return picture.toImageSync(raw.width, raw.height);
        } finally {
          picture.dispose();
          raw.dispose();
        }
      }

      if (effects.isEmpty) return snapshot();
      try {
        images.paint(false);
        final base = snapshot();
        try {
          for (final layer in artwork) {
            layer.cutout = true;
          }
          binding.rootPipelineOwner.flushPaint();
          images.paint(true);
          foreground = snapshot();
        } catch (_) {
          base.dispose();
          rethrow;
        }
        return base;
      } finally {
        images.restore();
      }
    });
    var image = render();
    if (loading.isNotEmpty || loadViewport != null) {
      // The real viewport has already been restored while the asset decodes.
      if (loadViewport case final load?) {
        if (!await load()) return {'status': 'native'};
        loadViewport = null;
      }
      await Future.wait(loading);
      if (_revision != revision ||
          binding.lifecycleState != AppLifecycleState.resumed) {
        return {'status': 'stale'};
      }
      loading.clear();
      effects.clear();
      browserLoop = null;
      regions.clear();
      image = render();
      if (loading.isNotEmpty || loadViewport != null) return {'status': 'busy'};
    }
    if (needsFlutterComposite) {
      return _capture(screen, rasterWidth, false, offsets);
    }
    if (needsDrawerComposite) {
      return _capture(screen, rasterWidth, playback, offsets, drawerOnly: true);
    }
    if (image == null) return {'status': 'native'};
    try {
      if (_revision == revision) {
        localImages.removeAll(rasterImages);
        if (_sampledImages) {
          _browserImages.retainAll(localImages);
        } else {
          _browserImages.addAll(localImages);
          _sampledImages = true;
        }
      }
      // Observe the exported clock before PNG encoding yields to Flutter.
      // A raster-only view or a different clock needs normal sampling across
      // all clients until the next revision.
      if (_revision == revision &&
          !_needsFlutterTicks &&
          independentArtwork.isNotEmpty) {
        final clock = browserLoop;
        if (clock == null ||
            !clock.isAnimating ||
            (_browserLoop != null && _browserLoop!.target != clock)) {
          _browserLoop = null;
          _needsFlutterTicks = true;
        } else {
          _browserLoop = WeakReference(clock);
          _loopElapsed = clock.lastElapsedDuration;
        }
      }
      final pictures = await Future.wait(
        [image, ?foreground].map((picture) async {
          final bytes = (await picture.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          return base64Encode(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        }),
      );
      if (_revision != revision ||
          binding.lifecycleState != AppLifecycleState.resumed) {
        return {'status': 'stale'};
      }
      final id = '$_session/$_revision/${++_serial}';
      final payload = {
        'status': 'ok',
        'frame': id,
        'animating': motion.animating,
        'image': pictures.first,
        if (regions.isNotEmpty) 'scrollRegions': regions,
        if (pictures.length > 1) 'foreground': pictures.last,
        if (pictures.length > 1) 'effects': effects,
        if (pictures.length > 1) 'sampleTime': motion.now.inMicroseconds,
      };
      _effectStarts.remove(view);
      if (motion.starts.isNotEmpty) {
        if (_effectStarts.length >= 32) {
          _effectStarts.remove(_effectStarts.keys.first);
        }
        _effectStarts[view] = motion.starts;
      }
      // Bound both the number and the aggregate size of retained images.
      int sizeOfFrame(Map<String, Object?> f) =>
          (f['image'] as String).length +
          ((f['foreground'] as String?)?.length ?? 0);
      final key = (screen, rasterWidth, playback, jsonEncode(offsets));
      _images.remove(key);
      const limit = 12 * 1024 * 1024;
      final size = sizeOfFrame(payload);
      if (size > limit) return payload;
      var total = size + _images.values.fold(0, (n, f) => n + sizeOfFrame(f));
      while (_images.isNotEmpty && (_images.length >= 8 || total > limit)) {
        total -= sizeOfFrame(_images.remove(_images.keys.first)!);
      }
      _images[key] = payload;
      return payload;
    } finally {
      image.dispose();
      foreground?.dispose();
    }
  }
}
