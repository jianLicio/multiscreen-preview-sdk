import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/src/panel_viewport.dart';

/// Keep one anchor in the route state for each independently scrollable pane.
/// During a synchronous panel capture, the device's scrollable stays available
/// for reattachment, including its active drag or ballistic activity. The
/// preview gets a copy of its offset and can clamp it to its own viewport.
class PanelScrollAnchor {
  PanelScrollAnchor({this.keepScrollOffset = false});

  /// Allow a device list with a PageStorageKey to restore its per-tab offset.
  final bool keepScrollOffset;
  final _device = GlobalKey<_PanelScrollState>();
  static int _nextRegion = 0;

  /// Native mirrors and Flutter scrollables share one offset map per profile.
  static String nextRegionId() => (++_nextRegion).toString();

  Object? _content;
  String? _region;

  double? requestedOffset(BuildContext context, Object content) =>
      content == _content
      ? PanelViewport.maybeOf(context)?.scrollOffsets[_region]
      : null;

  // Only opaque handles and viewport geometry cross the debug connection.
  static Map<String, Object?>? regionIn(Element element, RenderBox root) {
    if (element is! StatefulElement || element.state is! _PanelScrollState) {
      return null;
    }
    final state = element.state as _PanelScrollState;
    final id = state.widget.region;
    if (id == null || !state.controller.hasClients) return null;
    final position = state.controller.position;
    final horizontal = position.axis == Axis.horizontal;
    if (!position.hasContentDimensions ||
        (!horizontal && position.axisDirection != AxisDirection.down) ||
        !position.maxScrollExtent.isFinite) {
      return null;
    }
    // A preview of a draggable sheet spends the first part of its scroll
    // range expanding. Growing the viewport also reduces the list's range.
    final expanded = state.widget.expanded;
    final max =
        expanded +
        math.max(state.widget.roomToExpand, position.maxScrollExtent);
    if (max <= 0) return null;
    final box = position.context.notificationContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final rect = visibleRect(box, root);
    if (rect == null) return null;
    return {
      'id': id,
      if (horizontal) 'axis': 'horizontal',
      if (position.axisDirection == AxisDirection.left) 'reversed': true,
      'rect': rect,
      'offset': expanded + position.pixels.clamp(0.0, position.maxScrollExtent),
      'max': max,
      if (expanded > 0 || state.widget.roomToExpand > 0) 'draggableSheet': true,
    };
  }

  /// Bound each browser scroll area to the part painted in this frame.
  static List<double>? visibleRect(RenderBox box, RenderBox root) {
    var bounds = MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    ).intersect(Offset.zero & root.size);
    for (RenderObject node = box; node != root;) {
      final parent = node.parent!;
      if (!parent.paintsChild(node)) return null;
      final clip = parent.describeApproximatePaintClip(node);
      if (clip != null) {
        bounds = bounds.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(root), clip),
        );
      }
      node = parent;
    }
    if (bounds.isEmpty || !bounds.isFinite) return null;
    return [bounds.left, bounds.top, bounds.width, bounds.height];
  }

  Widget build(
    BuildContext context, {
    required Object content,
    // A draggable sheet supplies the controller that coordinates scrolling
    // with dismissal. Only the physical view uses that controller.
    ScrollController? deviceController,
    double expanded = 0,
    double roomToExpand = 0,
    required Widget Function(ScrollController) builder,
  }) {
    final viewport = PanelViewport.maybeOf(context);
    final projected = viewport?.size != null;
    if (viewport != null && content != _content) {
      _content = content;
      _region = nextRegionId();
    }
    final region = projected && ModalRoute.isCurrentOf(context) != false
        ? _region
        : null;
    final device = _device.currentState;
    final copyOffset =
        projected &&
        device != null &&
        device.widget.content == content &&
        device.controller.hasClients;
    final requested = viewport?.scrollOffsets[region];
    return _PanelScroll(
      key: projected ? null : _device,
      content: content,
      deviceController: projected ? null : deviceController,
      region: region,
      expanded: expanded,
      roomToExpand: roomToExpand,
      initialOffset: requested == null
          ? (copyOffset ? device.controller.offset : 0)
          : math.max(0, requested - expanded),
      keepScrollOffset: !projected && keepScrollOffset,
      builder: builder,
    );
  }
}

class _PanelScroll extends StatefulWidget {
  const _PanelScroll({
    super.key,
    required this.content,
    required this.deviceController,
    required this.region,
    required this.expanded,
    required this.roomToExpand,
    required this.initialOffset,
    required this.keepScrollOffset,
    required this.builder,
  });

  final Object content;
  final ScrollController? deviceController;
  final String? region;
  final double expanded;
  final double roomToExpand;
  final double initialOffset;
  final bool keepScrollOffset;
  final Widget Function(ScrollController) builder;

  @override
  State<_PanelScroll> createState() => _PanelScrollState();
}

class _PanelScrollState extends State<_PanelScroll> {
  ScrollController? _ownedController;
  ScrollController get controller {
    final external = widget.deviceController;
    if (external != null) return external;
    return _ownedController ??= widget.region != null
        ? _PreviewController(initialScrollOffset: widget.initialOffset)
        : ScrollController(
            initialScrollOffset: widget.initialOffset,
            keepScrollOffset: widget.keepScrollOffset,
          );
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(widget.content),
    child: widget.builder(controller),
  );

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }
}

// Content can shrink or switch layout between the wheel event and capture.
// Clamp during layout without starting any scroll activity on the app.
class _PreviewController extends ScrollController {
  _PreviewController({required super.initialScrollOffset})
    : super(keepScrollOffset: false);

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PreviewPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
  );
}

class _PreviewPosition extends ScrollPositionWithSingleContext {
  _PreviewPosition({
    required super.physics,
    required super.context,
    required double initialPixels,
  }) : _requested = initialPixels,
       super(initialPixels: 0, keepScrollOffset: false);

  double? _requested;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final bounded = (_requested ?? pixels).clamp(
      minScrollExtent,
      maxScrollExtent,
    );
    _requested = null;
    final changed = bounded != pixels;
    if (changed) correctPixels(bounded);
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent) &&
        !changed;
  }
}
