import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter/animation.dart' show Tween;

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

/// [bounds], made larger so that a place with some space around it fits.
MapBounds withPlace(MapBounds bounds, double x, double y) {
  const around = 0.6;
  return (
    left: math.min(bounds.left, x - around),
    bottom: math.min(bounds.bottom, y - around),
    right: math.max(bounds.right, x + around),
    top: math.max(bounds.top, y + around),
  );
}

/// Whether all of [content] is in [bounds].
bool isInside(MapBounds content, MapBounds bounds) =>
    content.left >= bounds.left &&
    content.right <= bounds.right &&
    content.bottom >= bounds.bottom &&
    content.top <= bounds.top;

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
  ///
  /// With [margin] pixels around it, and at least [minWidth] meters wide.
  factory MapView.fit(
    MapBounds bounds,
    Size size, {
    double margin = 16,
    double minWidth = 1,
  }) {
    final width = math.max(bounds.right - bounds.left, 1.0);
    final height = math.max(bounds.top - bounds.bottom, 1.0);
    final fitting = math.min((size.width - 2 * margin) / width,
        (size.height - 2 * margin) / height);
    final largest = math.min(60.0, size.width / minWidth);
    final scale = math.max(0.1, math.min(fitting, largest));
    return MapView(
      scale: scale,
      origin: Offset(
        size.width / 2 - (bounds.left + bounds.right) / 2 * scale,
        size.height / 2 + (bounds.bottom + bounds.top) / 2 * scale,
      ),
    );
  }

  /// As close to [part] as it takes to see it at least [shortest] pixels wide
  /// and high, or as close as [size] allows with [margin] pixels around it.
  MapView closerTo(
    MapBounds part,
    Size size, {
    required double shortest,
    required double margin,
  }) {
    final width = part.right - part.left;
    final height = part.top - part.bottom;
    final fitting = math.min((size.width - 2 * margin) / width,
        (size.height - 2 * margin) / height);
    final next = math.min(fitting, shortest / math.min(width, height));
    // Close enough already.
    if (next <= scale) return this;
    return MapView(
      scale: next,
      origin: Offset(
        size.width / 2 - (part.left + part.right) / 2 * next,
        size.height / 2 + (part.bottom + part.top) / 2 * next,
      ),
    );
  }

  Offset toCanvas(double x, double y) =>
      Offset(origin.dx + x * scale, origin.dy - y * scale);

  /// Place on the plan, dx to the right and dy upwards in meters.
  Offset toPlan(Offset canvas) => Offset(
      (canvas.dx - origin.dx) / scale, (origin.dy - canvas.dy) / scale);

  MapView moved(Offset by) => MapView(scale: scale, origin: origin + by);

  /// Zoom by [factor], keeping the place under [focus] where it is. Not
  /// further out than [smallest] pixels per meter.
  MapView zoomed(double factor, Offset focus, {double smallest = 0.1}) {
    final next = math.min(
        math.max(scale * factor, math.min(scale, smallest)), _maxScale);
    return MapView(
      scale: next,
      origin: focus + (origin - focus) * (next / scale),
    );
  }

  /// Moved so far that some of [part] stays on the canvas.
  MapView keeping(MapBounds part, Size size) {
    const visible = 60.0;
    // How far to move so that from..to does not leave 0..length.
    double back(double from, double to, double length) {
      final enough = math.min(visible, to - from);
      if (to < enough) return enough - to;
      if (from > length - enough) return length - enough - from;
      return 0;
    }

    final corner = toCanvas(part.left, part.top);
    final other = toCanvas(part.right, part.bottom);
    return moved(Offset(back(corner.dx, other.dx, size.width),
        back(corner.dy, other.dy, size.height)));
  }

  @override
  bool operator ==(Object other) =>
      other is MapView && other.scale == scale && other.origin == origin;

  @override
  int get hashCode => Object.hash(scale, origin);
}

/// Moves the plan smoothly when a room makes it larger.
class MapViewTween extends Tween<MapView> {
  MapViewTween({super.begin, super.end});

  @override
  MapView lerp(double t) => MapView(
        scale: begin!.scale + (end!.scale - begin!.scale) * t,
        origin: Offset.lerp(begin!.origin, end!.origin, t)!,
      );
}
