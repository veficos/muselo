import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../utils/view_measurement.dart';
import 'native_paper_event_dispatcher.dart';
import 'native_scroll_binding.dart';
import 'native_scroll_bridge.dart';
import 'native_view_clipping.dart';

/// A real RN measurement root, including a separate modal root.
abstract interface class NativeMeasurementRootMarker {}

abstract interface class NativeClippingViewportMarker {
  bool get nativeClippingEnabled;
  NativeScrollBinding? get nativeClippingBinding;
  ScrollPosition? get nativeClippingPosition;
  RenderObject? get nativeClippingActualViewport;
  void prepareNativeClipping();
}

abstract interface class NativeClippingContentMarker {
  bool get nativeClippingContentEnabled;
}

abstract interface class NativeClippingCellMarker {
  bool get nativeClippingAnimationActive;
}

class NativeClippingScrollTransform {
  const NativeClippingScrollTransform({
    required this.binding,
    required this.sampledPixels,
    required this.axisDirection,
  });
  final NativeScrollBinding? binding;
  final double? sampledPixels;
  final AxisDirection axisDirection;
}

NativeClippingScrollTransform? nativeClippingScrollTransform({
  required RenderObject viewport,
  required NativePaperEventDispatcher dispatcher,
}) {
  final bridge = NativeScrollBridge.forDispatcher(dispatcher);
  final layout = bridge?.viewportLayout(viewport);
  if (layout != null) {
    final binding = layout.binding;
    final valid =
        identical(layout.position, binding.position) &&
        layout.positionGeneration == binding.positionGeneration &&
        layout.position.hasPixels;
    return NativeClippingScrollTransform(
      binding: valid ? binding : null,
      sampledPixels: valid
          ? viewport is RenderViewportBase
                ? layout.logicalOffset
                : layout.position.pixels
          : null,
      axisDirection: layout.position.axisDirection,
    );
  }
  if (viewport is RenderViewportBase && viewport.offset is ScrollPosition) {
    final position = viewport.offset as ScrollPosition;
    if (bridge?.expectsNativeBinding(position) == true) {
      return NativeClippingScrollTransform(
        binding: null,
        sampledPixels: null,
        axisDirection: position.axisDirection,
      );
    }
  }
  RenderObject? ancestor = viewport.parent;
  while (ancestor != null) {
    final marker = ancestor is NativeClippingViewportMarker
        ? ancestor as NativeClippingViewportMarker
        : null;
    if (marker != null &&
        identical(marker.nativeClippingActualViewport, viewport)) {
      final position = marker.nativeClippingPosition;
      final binding = marker.nativeClippingBinding;
      if (position != null &&
          (binding == null || identical(binding.dispatcher, dispatcher))) {
        return NativeClippingScrollTransform(
          binding: null,
          sampledPixels: null,
          axisDirection: position.axisDirection,
        );
      }
      return null;
    }
    ancestor = ancestor.parent;
  }
  return null;
}

final _graphs = <NativePaperEventDispatcher, _ClippingGraph>{};
bool _framesRegistered = false;

void registerNativeMeasurementRoot({
  required RenderObject root,
  required NativePaperEventDispatcher dispatcher,
  required int viewId,
  required double Function() density,
}) {
  if (!_framesRegistered) {
    _framesRegistered = true;
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => commitNativeClippingGraphs(),
      );
    });
  }
  final graph = _graphs.putIfAbsent(
    dispatcher,
    () => _ClippingGraph(dispatcher),
  );
  graph.registerRoot(root, viewId, density);
}

void detachNativeMeasurementRoot({
  required RenderObject root,
  required NativePaperEventDispatcher dispatcher,
}) => _graphs[dispatcher]?.detach(root);

void unregisterNativeMeasurementRoot({
  required RenderObject root,
  required NativePaperEventDispatcher dispatcher,
}) {
  final graph = _graphs[dispatcher];
  graph?.disposeObject(root);
  graph?.roots.remove(root);
  if (graph != null && graph.roots.isEmpty && graph.nodes.isEmpty) {
    _graphs.remove(dispatcher);
  }
}

/// Called after layout, before the same batch's geometry descriptors.
void commitNativeClippingGraphs() {
  for (final graph in List<_ClippingGraph>.of(_graphs.values)) {
    graph.commit();
  }
}

void detachNativeClippingRenderObject(RenderObject object) {
  for (final graph in _graphs.values) {
    graph.detach(object);
  }
}

void disposeNativeClippingRenderObject(RenderObject object) {
  for (final graph in _graphs.values) {
    graph.disposeObject(object);
  }
}

/// Pure attachment identity lookup. UI execution decides whether this node
/// still reaches a root; Dart never precomputes native clipping eligibility.
int? nativeClippingNodeForMeasurement({
  required RenderObject target,
  required RenderObject measurementRoot,
  required NativePaperEventDispatcher dispatcher,
}) {
  final graph = _graphs[dispatcher];
  if (graph == null || !graph.roots.containsKey(measurementRoot)) return null;
  RenderObject? cursor = target;
  while (cursor != null) {
    final node = graph.aliases[cursor];
    if (node != null) return node.committed ? node.tag : null;
    if (cursor is NativeClippingCellMarker ||
        cursor is NativeClippingViewportMarker ||
        cursor is NativeClippingContentMarker)
      return null;
    if (identical(cursor, measurementRoot)) break;
    if (cursor is NativeMeasurementRootMarker) return null;
    cursor = cursor.parent;
  }
  return null;
}

class _Root {
  _Root(this.node, this.viewId, this.density);
  final _Node node;
  int viewId;
  double Function() density;
}

class _Node {
  _Node(this.key, this.tag, {this.binding});
  final Object key;
  final int tag;
  final NativeScrollBinding? binding;
  final contentKey = Object();
  final children = <_Node>{};
  _Node? parent;
  RenderBox? coordinateBox;
  Offset coordinateOffset = Offset.zero;
  NativeClipRect bounds = NativeClipRect.empty;
  bool enabled = false, animation = false, committed = false;
  int? throttle;
  bool? hasDispatcher;
}

class _Desired {
  _Desired(
    this.node,
    this.parent,
    this.bounds,
    this.enabled, {
    this.animation = false,
    this.lateEnable = false,
  });
  final _Node node;
  final _Node? parent;
  final NativeClipRect bounds;
  final bool enabled, animation, lateEnable;
}

class _ClippingGraph {
  _ClippingGraph(this.dispatcher);
  final NativePaperEventDispatcher dispatcher;
  final roots = <RenderObject, _Root>{};
  final nodes = <Object, _Node>{};
  final aliases = <RenderObject, _Node>{};

  void op(List<Object?> value) => dispatcher.enqueueClippingOperation(value);

  _Node node(Object key, {NativeScrollBinding? binding, bool root = false}) =>
      nodes.putIfAbsent(key, () {
        final value = _Node(
          key,
          binding?.scrollNodeTag ?? dispatcher.createClippingNode(root ? 0 : 1),
          binding: binding,
        );
        if (binding != null) binding.beforeDrop = () => beforeDrop(value);
        return value;
      });

  void registerRoot(RenderObject root, int viewId, double Function() density) {
    final existing = roots[root];
    if (existing != null) {
      existing.viewId = viewId;
      existing.density = density;
    } else {
      final value = node(root, root: true);
      value.committed = true;
      aliases[root] = value;
      roots[root] = _Root(value, viewId, density);
    }
  }

  void unlink(_Node value) {
    final parent = value.parent;
    if (parent == null) return;
    op([11, parent.tag, value.tag]);
    parent.children.remove(value);
    value.parent = null;
  }

  void detach(RenderObject object) {
    final value = aliases[object] ?? nodes[object];
    if (value == null) return;
    if (roots.containsKey(object)) {
      for (final child in List<_Node>.of(value.children)) {
        unlink(child);
      }
    } else {
      unlink(value);
    }
  }

  void isolateScrollChildren(_Node value) {
    for (final child in List<_Node>.of(value.children)) {
      if (child.binding != null) {
        unlink(child);
      } else {
        isolateScrollChildren(child);
      }
    }
  }

  void forget(_Node value) {
    for (final child in List<_Node>.of(value.children)) {
      forget(child);
    }
    nodes.remove(value.key);
    aliases.removeWhere((_, node) => identical(node, value));
    value.children.clear();
    value.parent = null;
  }

  void beforeDrop(_Node value) {
    isolateScrollChildren(value);
    unlink(value);
    forget(value);
  }

  void disposeObject(RenderObject object) {
    final value = aliases[object] ?? nodes[object];
    if (value == null) return;
    if (value.binding != null) {
      unlink(value);
      aliases.remove(object);
      return;
    }
    isolateScrollChildren(value);
    unlink(value);
    op([16, value.tag]);
    forget(value);
  }

  void commit() {
    final desired = <_Desired>[];
    final metrics =
        <(NativeScrollBinding, double, NativeClipRect, NativeClipRect)>[];
    final visited = <_Node>{};
    final nextAliases = <RenderObject, _Node>{};
    for (final entry in roots.entries.toList()) {
      final root = entry.key;
      if (!root.attached || root is! RenderBox || !root.hasSize) continue;
      final rootNode = entry.value.node;
      final density = entry.value.density();
      int pixel(double value) => measurementRoundPixel(value * density);
      NativeClipRect ownBounds(RenderBox box) =>
          NativeClipRect(0, 0, pixel(box.size.width), pixel(box.size.height));
      NativeClipRect bounds(RenderBox box, _Node parent) {
        final basis = parent.coordinateBox!;
        final origin =
            MatrixUtils.transformPoint(box.getTransformTo(basis), Offset.zero) +
            parent.coordinateOffset;
        return NativeClipRect(
          pixel(origin.dx),
          pixel(origin.dy),
          pixel(origin.dx + box.size.width),
          pixel(origin.dy + box.size.height),
        );
      }

      rootNode.coordinateBox = root;
      rootNode.coordinateOffset = Offset.zero;
      desired.add(_Desired(rootNode, null, ownBounds(root), false));
      visited.add(rootNode);
      nextAliases[root] = rootNode;

      void visit(RenderObject object, _Node parent) {
        if (!object.attached || object is NativeMeasurementRootMarker) return;
        _Node current = parent;
        NativeScrollBinding? binding;
        bool scrollEnabled = false;
        if (object is NativeClippingViewportMarker) {
          final marker = object as NativeClippingViewportMarker;
          marker.prepareNativeClipping();
          binding = marker.nativeClippingBinding;
          scrollEnabled = marker.nativeClippingEnabled;
        }
        if (object is RenderAbstractViewport && binding == null) {
          binding = NativeScrollBridge.forDispatcher(
            dispatcher,
          )?.viewportLayout(object)?.binding;
        }
        if (binding != null && !identical(binding.dispatcher, dispatcher))
          binding = null;
        if (binding != null &&
            object is RenderBox &&
            object.hasSize &&
            !visited.contains(nodes[binding])) {
          final scroll = node(binding, binding: binding);
          scroll.coordinateBox = object;
          scroll.coordinateOffset = Offset.zero;
          desired.add(
            _Desired(
              scroll,
              parent,
              bounds(object, parent),
              scrollEnabled,
              lateEnable: true,
            ),
          );
          visited.add(scroll);
          nextAliases[object] = scroll;

          RenderObject? actualViewport = object is NativeClippingViewportMarker
              ? (object as NativeClippingViewportMarker)
                    .nativeClippingActualViewport
              : null;
          RenderBox? explicitContent;
          void find(RenderObject candidate) {
            if (candidate is NativeMeasurementRootMarker ||
                candidate is NativeClippingViewportMarker ||
                candidate is NativeClippingCellMarker)
              return;
            if (candidate is RenderAbstractViewport)
              actualViewport ??= candidate;
            if (candidate is NativeClippingContentMarker &&
                candidate is RenderBox) {
              explicitContent ??= candidate;
            }
            candidate.visitChildren(find);
          }

          if (object is RenderAbstractViewport) actualViewport = object;
          object.visitChildren(find);
          final sample = actualViewport == null
              ? null
              : nativeClippingScrollTransform(
                  viewport: actualViewport!,
                  dispatcher: dispatcher,
                );
          final offset = sample?.sampledPixels;
          if (offset == null) {
            void retain(_Node value) {
              visited.add(value);
              for (final child in value.children) {
                retain(child);
              }
            }

            retain(scroll);
            return;
          }
          final horizontal =
              axisDirectionToAxis(sample!.axisDirection) == Axis.horizontal;
          final reversed =
              sample.axisDirection == AxisDirection.up ||
              sample.axisDirection == AxisDirection.left;
          final scrollShift = horizontal
              ? Offset(reversed ? -offset : offset, 0)
              : Offset(0, reversed ? -offset : offset);
          var extent = 0.0;
          actualViewport?.visitChildren((child) {
            if (child is RenderSliver)
              extent += child.geometry?.scrollExtent ?? 0;
            if (child is RenderBox && child.hasSize) {
              extent = horizontal ? child.size.width : child.size.height;
            }
          });
          final content = node(scroll.contentKey);
          final box = explicitContent;
          NativeClipRect contentBounds;
          if (box != null && box.hasSize) {
            final origin =
                MatrixUtils.transformPoint(
                  box.getTransformTo(object),
                  Offset.zero,
                ) +
                scrollShift;
            contentBounds = NativeClipRect(
              pixel(origin.dx),
              pixel(origin.dy),
              pixel(origin.dx + box.size.width),
              pixel(origin.dy + box.size.height),
            );
            content.coordinateBox = box;
            content.coordinateOffset = Offset.zero;
          } else {
            contentBounds = NativeClipRect(
              0,
              0,
              pixel(horizontal ? extent : object.size.width),
              pixel(horizontal ? object.size.height : extent),
            );
            content.coordinateBox = object;
            content.coordinateOffset = scrollShift;
          }
          final contentEnabled = box is NativeClippingContentMarker
              ? (box as NativeClippingContentMarker)
                    .nativeClippingContentEnabled
              : object is NativeClippingViewportMarker;
          metrics.add((
            binding,
            density,
            bounds(object, parent),
            contentBounds,
          ));
          desired.add(
            _Desired(
              content,
              scroll,
              contentBounds,
              contentEnabled,
              lateEnable: true,
            ),
          );
          visited.add(content);
          if (box != null) nextAliases[box] = content;
          current = content;
        } else if (object is NativeClippingContentMarker &&
            nextAliases.containsKey(object)) {
          current = nextAliases[object]!;
        } else if (object is RenderBox &&
            object.hasSize &&
            (object is NativeClippingViewportMarker ||
                object is NativeClippingCellMarker)) {
          final value = node(object);
          value.coordinateBox = object;
          value.coordinateOffset = Offset.zero;
          desired.add(
            _Desired(
              value,
              parent,
              bounds(object, parent),
              object is NativeClippingViewportMarker &&
                  (object as NativeClippingViewportMarker)
                      .nativeClippingEnabled,
              animation:
                  object is NativeClippingCellMarker &&
                  (object as NativeClippingCellMarker)
                      .nativeClippingAnimationActive,
            ),
          );
          visited.add(value);
          nextAliases[object] = value;
          current = value;
        }
        object.visitChildren((child) => visit(child, current));
      }

      root.visitChildren((child) => visit(child, rootNode));
    }

    for (final value in nodes.values.toList()) {
      if (!visited.contains(value) &&
          value.parent != null &&
          visited.contains(value.parent)) {
        unlink(value);
      }
    }
    for (final item in desired) {
      final value = item.node;
      if (value.animation != item.animation) {
        op([14, value.tag, 0, 0, item.animation]);
        value.animation = item.animation;
      }
    }
    final byNode = {for (final item in desired) item.node: item};
    final publication = <_Desired>[];
    final added = <_Node>{};
    final installingContent = <_Node>{};
    for (final item in desired) {
      final scroll = item.node;
      if (scroll.binding != null) {
        final content = nodes[scroll.contentKey];
        final contentItem = byNode[content];
        if (content != null &&
            contentItem != null &&
            !identical(content.parent, scroll)) {
          installingContent.add(scroll);
          if (added.add(content)) publication.add(contentItem);
        }
      }
      if (added.add(scroll)) publication.add(item);
    }
    for (final item in publication) {
      final value = item.node;
      if (!identical(value.parent, item.parent)) unlink(value);
      final binding = value.binding;
      if (binding != null &&
          (value.throttle != binding.events.throttle ||
              value.hasDispatcher != binding.events.hasDispatcher)) {
        op([
          15,
          value.tag,
          binding.events.throttle,
          binding.events.hasDispatcher,
        ]);
        value.throttle = binding.events.throttle;
        value.hasDispatcher = binding.events.hasDispatcher;
      }
      if (value.committed && value.enabled != item.enabled) {
        op([13, value.tag, item.enabled]);
        value.enabled = item.enabled;
      }
      final force = installingContent.contains(value) && value.committed;
      if (!value.committed || value.bounds != item.bounds || force) {
        final b = item.bounds;
        op([12, value.tag, b.left, b.top, b.right, b.bottom, force]);
        value.bounds = b;
      }
      if (value.parent == null && item.parent != null) {
        op([10, item.parent!.tag, value.tag]);
        value.parent = item.parent;
        item.parent!.children.add(value);
      }
      if (!value.committed && !item.lateEnable && item.enabled) {
        op([13, value.tag, true]);
        value.enabled = true;
      }
    }
    for (final item in desired.reversed) {
      final value = item.node;
      if (!value.committed && item.lateEnable && item.enabled) {
        op([13, value.tag, true]);
        value.enabled = true;
      }
      value.committed = true;
    }
    for (final metric in metrics) {
      final (binding, density, viewport, content) = metric;
      binding.configureMetrics(
        density: density,
        viewportWidth: viewport.width / density,
        viewportHeight: viewport.height / density,
        contentWidth: content.width / density,
        contentHeight: content.height / density,
      );
    }
    for (final item in desired) {
      final binding = item.node.binding;
      if (binding != null && visited.contains(nodes[item.node.contentKey])) {
        binding.publishInitialOffset();
      }
    }
    aliases.addAll(nextAliases);
  }
}
