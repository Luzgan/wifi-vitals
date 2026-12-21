import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/room_label.dart';
import '../../data/models/wall_segment.dart';

/// A part of the plan in meters, y upwards.
typedef MapBounds = ({double left, double bottom, double right, double top});

/// The area that rooms, readings and old drawings cover. Null when there is
/// nothing on the plan.
MapBounds? boundsOf({
  List<Room> rooms = const [],
  List<HeatmapPoint> points = const [],
  List<WallSegment> walls = const [],
  List<RoomLabel> labels = const [],
}) {
  // Around a reading some of its color should be visible.
  const around = 1.5;
  final xs = [
    for (final r in rooms) ...[r.left, r.right],
    for (final p in points) ...[p.x - around, p.x + around],
    for (final w in walls) ...[w.x1, w.x2],
    for (final l in labels) l.x,
  ];
  final ys = [
    for (final r in rooms) ...[r.bottom, r.top],
    for (final p in points) ...[p.y - around, p.y + around],
    for (final w in walls) ...[w.y1, w.y2],
    for (final l in labels) l.y,
  ];
  if (xs.isEmpty) return null;
  return (
    left: xs.reduce(math.min),
    bottom: ys.reduce(math.min),
    right: xs.reduce(math.max),
    top: ys.reduce(math.max),
  );
}

/// Whether all of [content] is in [bounds], [margin] meters away from the edge.
bool isInside(MapBounds content, MapBounds bounds, {double margin = 0}) =>
    content.left >= bounds.left + margin &&
    content.right <= bounds.right - margin &&
    content.bottom >= bounds.bottom + margin &&
    content.top <= bounds.top - margin;

/// [content] with free space around it, to draw the next room.
MapBounds withSpaceToDraw(MapBounds content) {
  const around = 2.0;
  double missing(double from, double to, double wanted) =>
      math.max(0, (wanted - (to - from)) / 2);
  final left = content.left - around, right = content.right + around;
  final bottom = content.bottom - around, top = content.top + around;
  final moreX = missing(left, right, 10), moreY = missing(bottom, top, 12);
  return (
    left: left - moreX,
    bottom: bottom - moreY,
    right: right + moreX,
    top: top + moreY,
  );
}

/// Which part of the plan is on the canvas, and how large.
class MapView {
  /// Pixels per meter.
  final double scale;

  /// Where the point (0, 0) of the plan is on the canvas.
  final Offset origin;

  const MapView({required this.scale, required this.origin});

  static const _maxScale = 160.0;

  /// Shown before anything is drawn: 10 m wide, enough for a few rooms.
  static const emptyPlan = (left: 0.0, bottom: 0.0, right: 10.0, top: 12.0);

  /// Show all of [bounds] in the middle of [size], however large it is.
  factory MapView.fit(MapBounds bounds, Size size, {double margin = 16}) {
    final width = math.max(bounds.right - bounds.left, 1.0);
    final height = math.max(bounds.top - bounds.bottom, 1.0);
    final scale = math
        .min((size.width - 2 * margin) / width,
            (size.height - 2 * margin) / height)
        .clamp(0.1, 60.0);
    return MapView(
      scale: scale,
      origin: Offset(
        size.width / 2 - (bounds.left + bounds.right) / 2 * scale,
        size.height / 2 + (bounds.bottom + bounds.top) / 2 * scale,
      ),
    );
  }

  Offset toCanvas(double x, double y) =>
      Offset(origin.dx + x * scale, origin.dy - y * scale);

  /// Place on the plan, dx to the right and dy upwards in meters.
  Offset toPlan(Offset canvas) => Offset(
      (canvas.dx - origin.dx) / scale, (origin.dy - canvas.dy) / scale);

  MapView moved(Offset by) => MapView(scale: scale, origin: origin + by);

  /// Zoom by [factor], keeping the place under [focus] where it is.
  MapView zoomed(double factor, Offset focus) {
    // A plan that only fits when it is smaller than 2 pixels per meter can
    // stay that small.
    final next =
        math.min(math.max(scale * factor, math.min(scale, 2.0)), _maxScale);
    return MapView(
      scale: next,
      origin: focus + (origin - focus) * (next / scale),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MapView && other.scale == scale && other.origin == origin;

  @override
  int get hashCode => Object.hash(scale, origin);
}
