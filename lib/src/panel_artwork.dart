import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The two paints preserve the actual clips and foreground of the Flutter
/// scene. The browser plays the bundled artwork between those two surfaces.
class PanelArtwork extends SingleChildRenderObjectWidget {
  const PanelArtwork(this.spec, {required super.child, super.key});

  final Map<String, Object?> spec;

  @override
  PanelArtworkBox createRenderObject(BuildContext context) =>
      PanelArtworkBox(spec);

  @override
  void updateRenderObject(BuildContext context, PanelArtworkBox renderObject) {
    renderObject.spec = spec;
    renderObject.cutout = false;
  }
}

class PanelArtworkBox extends RenderProxyBox {
  PanelArtworkBox(this.spec);
  Map<String, Object?> spec;
  bool _cutout = false;

  set cutout(bool value) {
    if (value == _cutout) return;
    _cutout = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_cutout) {
      context.canvas.drawRect(
        offset & size,
        Paint()..blendMode = BlendMode.clear,
      );
    }
  }

  Map<String, Object?>? placement(RenderBox root) =>
      artworkPlacement(this, root, spec);
}

Map<String, Object?>? artworkPlacement(
  RenderBox box,
  RenderBox root,
  Map<String, Object?> spec,
) {
  if (!box.hasSize) return null;
  final size = box.size;
  if (size.isEmpty) return null;
  final transform = box.getTransformTo(root);
  final m = transform.storage;
  var clip = Offset.zero & root.size;
  RenderObject node = box;
  while (node != root) {
    final ancestor = node.parent!;
    if (!ancestor.paintsChild(node)) return null;
    final bounds = ancestor.describeApproximatePaintClip(node);
    if (bounds != null) {
      clip = clip.intersect(
        MatrixUtils.transformRect(ancestor.getTransformTo(root), bounds),
      );
    }
    node = ancestor;
  }
  if (!clip.overlaps(
    MatrixUtils.transformRect(transform, Offset.zero & size),
  )) {
    return null;
  }
  return {
    ...spec,
    'size': [size.width, size.height],
    'matrix': [m[0], m[1], m[4], m[5], m[12], m[13]],
    'clip': [clip.left, clip.top, clip.width, clip.height],
  };
}

/// Capture ordinary Image.asset loops without inserting a widget into the app.
/// Repaint only their enclosing boundaries, then restore the actual Flutter paint.
class ProjectedImages {
  final _images = <RenderImage>{};
  final _boundaries = <RenderObject>{};

  String? assetName(Element element) {
    final raw = element.widget as RawImage;
    final widget = element.findAncestorWidgetOfExactType<Image>();
    final source = widget?.image;
    if (source is! AssetImage && source is! ExactAssetImage) return null;
    final provider = source as AssetBundleImageProvider;
    if (provider is AssetImage && provider.bundle != null ||
        provider is ExactAssetImage && provider.bundle != null)
      return null;
    return raw.debugImageLabel ??
        (source is AssetImage
            ? source.keyName
            : (source as ExactAssetImage).keyName);
  }

  Map<String, Object?>? add(Element element, RenderBox root, Object? id) {
    final raw = element.widget as RawImage;
    if (raw.color != null ||
        raw.opacity != null ||
        raw.invertColors ||
        raw.matchTextDirection ||
        raw.centerSlice != null ||
        raw.repeat != ImageRepeat.noRepeat ||
        raw.alignment != Alignment.center ||
        !TickerMode.getValuesNotifier(element).value.enabled ||
        element.findAncestorWidgetOfExactType<PanelArtwork>() != null)
      return null;
    if (id is! String) return null;
    final image = element.renderObject! as RenderImage;
    final fit = switch (raw.fit) {
      BoxFit.contain => 'contain',
      BoxFit.cover => 'cover',
      BoxFit.fill => 'fill',
      null || BoxFit.scaleDown when raw.scale == 1 => 'scale-down',
      _ => null,
    };
    if (fit == null) return null;
    RenderObject? boundary;
    for (RenderObject? node = image; node != null; node = node.parent) {
      if (node is RenderOpacity && node.opacity != 1 ||
          node is RenderAnimatedOpacity && node.opacity.value != 1 ||
          node.debugLayer is ColorFilterLayer ||
          node.debugLayer is ImageFilterLayer ||
          node is RenderShaderMask)
        return null;
      if (node.isRepaintBoundary) boundary ??= node;
      if (node == root) break;
    }
    if (boundary?.debugLayer is! OffsetLayer || !boundary!.debugLayer!.attached)
      return null;
    final placement = artworkPlacement(image, root, {'asset': id, 'fit': fit});
    if (placement != null) {
      _images.add(image);
      _boundaries.add(boundary);
    }
    return placement;
  }

  void paint(bool cutout) {
    for (final node in _boundaries) {
      PaintingContext.debugInstrumentRepaintCompositedChild(
        node,
        customContext: _ImagePaint(
          node.debugLayer! as OffsetLayer,
          node.paintBounds,
          _images,
          cutout,
        ),
      );
    }
  }

  void restore() {
    for (final node in _boundaries) {
      node.markNeedsPaint();
    }
  }
}

class _ImagePaint extends PaintingContext {
  _ImagePaint(super.layer, super.bounds, this.images, this.cutout);
  final Set<RenderImage> images;
  final bool cutout;

  @override
  PaintingContext createChildContext(ContainerLayer childLayer, Rect bounds) =>
      _ImagePaint(childLayer, bounds, images, cutout);

  @override
  void paintChild(RenderObject child, Offset offset) {
    if (!images.contains(child)) return super.paintChild(child, offset);
    if (cutout) {
      canvas.drawRect(
        offset & (child as RenderImage).size,
        Paint()..blendMode = BlendMode.clear,
      );
    }
  }
}
