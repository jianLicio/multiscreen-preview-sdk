import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/src/panel_scroll_anchor.dart';
import 'package:multiscreen_preview/src/panel_viewport.dart';

/// A passive renderer hosted by the app. Only image pixels and scroll metrics
/// cross the preview boundary. The document never reaches the paired browser.
typedef PanelWebViewPixels = ({Uint8List png, double offset, double maxScroll});

class PanelWebViewDocument {
  const PanelWebViewDocument({
    required this.version,
    required this.render,
    this.release,
  });

  final Future<int?> Function() version;
  final Future<PanelWebViewPixels?> Function(
    int version,
    Size size,
    double offset,
  )
  render;
  final VoidCallback? release;
}

/// Projects pixels from the active opt-in WebView. The native
/// child keeps its phone constraints, focus, history and scroll position.
class PanelWebView extends SingleChildRenderObjectWidget {
  const PanelWebView({
    this.capture,
    this.document,
    this.publicPage,
    this.createGalleryAccess,
    required super.child,
    super.key,
  }) : assert((capture == null) != (document == null));

  final Future<Uint8List?> Function()? capture;
  final PanelWebViewDocument? document;
  final Uri? publicPage;
  final Future<Uri?> Function()? createGalleryAccess;
  @override
  PanelWebViewBox createRenderObject(BuildContext context) {
    final box = PanelWebViewBox();
    updateRenderObject(context, box);
    return box;
  }

  @override
  void updateRenderObject(BuildContext context, PanelWebViewBox renderObject) {
    final viewport = PanelViewport.maybeOf(context);
    renderObject
      ..capture = capture
      ..document = document
      ..publicPage = publicPage
      ..createGalleryAccess = createGalleryAccess
      ..current = ModalRoute.isCurrentOf(context) != false
      ..projected = viewport?.size != null
      .._requestedOffset = viewport?.scrollOffsets[renderObject._region] ?? 0;
  }
}

class PanelWebViewBox extends RenderProxyBox {
  static final _attached = <PanelWebViewBox>{};
  Future<Uint8List?> Function()? capture;
  PanelWebViewDocument? document;
  ({Size size, double requested, double actual, double max})? _viewport;
  bool get ready =>
      snapshot != null &&
      (document == null ||
          (_viewport?.size == size &&
              _viewport?.requested == _requestedOffset));
  Uri? publicPage;
  Future<Uri?> Function()? createGalleryAccess;
  bool current = false;
  ui.Image? snapshot;
  bool _projected = false;
  Size? _deviceSize;
  String? _region;
  double _requestedOffset = 0;

  double get _overflow {
    final image = snapshot;
    if (image == null || !hasSize || size.isEmpty) return 0;
    return size.width * image.height / image.width - size.height;
  }

  // Scrolling the projected bitmap must never send gestures to a checkout
  // or change the offset of another profile.
  Map<String, Object?>? scrollRegion(RenderBox root) {
    final max = _viewport?.max ?? _overflow;
    if (!current || !_projected || _region == null || max < 1) return null;
    final rect = PanelScrollAnchor.visibleRect(this, root);
    if (rect == null) return null;
    return {
      'id': _region,
      'rect': rect,
      'offset': _viewport?.actual ?? _requestedOffset.clamp(0.0, max),
      'max': max,
    };
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _attached.add(this);
  }

  @override
  void detach() {
    _attached.remove(this);
    super.detach();
  }

  set projected(bool value) {
    if (value == _projected) return;
    _projected = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  @override
  void performLayout() {
    if (_projected) {
      // Never lay out the platform view at the virtual screen size.
      size = constraints.constrain(_deviceSize ?? Size.zero);
      return;
    }
    super.performLayout();
    if (_deviceSize != size) {
      _deviceSize = size;
      // Only a bitmap depends on the device geometry. Keep the browser's
      // scroll handle when the user turns a phone with a live document.
      if (document == null || _region == null) {
        _region = PanelScrollAnchor.nextRegionId();
      }
    }
  }

  @override
  bool paintsChild(RenderObject child) => !_projected;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_projected) {
      super.paint(context, offset);
    } else if (snapshot case final image? when current && ready) {
      if (document != null) {
        // The renderer already applied the profile's CSS viewport and scroll.
        paintImage(
          canvas: context.canvas,
          rect: offset & size,
          image: image,
          fit: BoxFit.fill,
        );
        return;
      }
      // Fit the web content to the available width. fitWidth crops the source
      // vertically, so the bitmap cannot paint over menus or system bars.
      final max = _overflow;
      final fraction = max < 1 ? 0.0 : _requestedOffset.clamp(0.0, max) / max;
      paintImage(
        canvas: context.canvas,
        rect: offset & size,
        image: image,
        fit: BoxFit.fitWidth,
        alignment: Alignment(0, 2 * fraction - 1),
      );
    }
  }
}

/// Retains one decoded viewport. The session caches the completed frames
/// separately for each virtual screen and scroll position.
class PanelWebViewFrames {
  PanelWebViewBox? _source;
  String? _sourceRegion;
  int? _version;
  Uint8List? _bytes;
  Duration? _lastRead;
  ui.Image? _image;

  Uri? get publicPage => _source?.publicPage;
  PanelWebViewBox? get gallery {
    final source = _source;
    return source != null &&
            source.attached &&
            source.current &&
            source.createGalleryAccess != null
        ? source
        : null;
  }

  PanelWebViewBox? get mirroredSurface =>
      _image == null && _version == null ? null : _source;

  void _discardPixels() {
    _source?.snapshot = null;
    _source?._viewport = null;
    _image?.dispose();
    _image = null;
  }

  void clear() {
    _discardPixels();
    _source?.document?.release?.call();
    _version = null;
    _source = null;
    _sourceRegion = null;
    _bytes = null;
    _lastRead = null;
  }

  Future<bool> refresh(Duration now) async {
    final source = PanelWebViewBox._attached
        .where((box) => box.current)
        .singleOrNull;
    // A rotation or keyboard resize invalidates the phone bitmap immediately,
    // even during the polling interval. Simulated sizes never change this key.
    final region = source?._region;
    final changed = source != _source || region != _sourceRegion;
    if (changed) clear();
    if (source == null) return changed;
    if (_lastRead case final previous?) {
      if (now - previous < const Duration(milliseconds: 650)) return false;
    }
    _source = source;
    _sourceRegion = region;
    _lastRead = now;
    bool stillCurrent() {
      if (source != _source || region != _sourceRegion) return false;
      if (source.attached && source.current && region == source._region) {
        return true;
      }
      // The phone rotated or navigated while Android or the codec was busy.
      clear();
      return false;
    }

    final document = source.document;
    if (document != null) {
      int? version;
      try {
        version = await document.version();
      } on PlatformException {
        // The source closed or stopped allowing the preview.
      } on MissingPluginException {
        // An older app cannot safely supply independent viewports.
      }
      if (!stillCurrent()) return true;
      if (!changed && _version == version) return false;
      _discardPixels();
      _version = version;
      return true;
    }

    Uint8List? bytes;
    try {
      bytes = await source.capture!();
    } on PlatformException {
      // A detached WebView has no pixels to project.
    } on MissingPluginException {
      // A panel APK built before native snapshots uses the device fallback.
    }
    if (!stillCurrent()) return true;
    if (!changed && listEquals(_bytes, bytes)) return false;
    ui.Image? image;
    if (bytes != null) {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }
    if (!stillCurrent()) {
      image?.dispose();
      return true;
    }
    source.snapshot = image;
    _image?.dispose();
    _bytes = bytes;
    _image = image;
    return true;
  }

  // Measure during the synchronous projection; invoke only after Flutter has
  // restored the phone, so awaiting Android cannot leave the app resized.
  Future<bool> Function()? requestFor(PanelWebViewBox surface) {
    final document = surface.document;
    final version = _version;
    if (surface != _source ||
        document == null ||
        version == null ||
        !surface.hasSize ||
        surface.size.isEmpty)
      return null;
    final size = surface.size;
    final offset = surface._requestedOffset;
    bool current() =>
        surface == _source &&
        surface.attached &&
        surface.current &&
        _version == version;
    return () async {
      if (!current()) return false;
      PanelWebViewPixels? pixels;
      try {
        pixels = await document.render(version, size, offset);
      } on PlatformException {
        return false;
      } on MissingPluginException {
        return false;
      }
      if (!current() ||
          pixels == null ||
          pixels.png.isEmpty ||
          !pixels.maxScroll.isFinite ||
          !pixels.offset.isFinite)
        return false;
      final codec = await ui.instantiateImageCodec(pixels.png);
      final ui.Image image;
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      if (!current()) {
        image.dispose();
        return false;
      }
      _discardPixels();
      _image = image;
      surface.snapshot = image;
      surface._viewport = (
        size: size,
        requested: offset,
        actual: pixels.offset,
        max: pixels.maxScroll,
      );
      return true;
    };
  }
}
