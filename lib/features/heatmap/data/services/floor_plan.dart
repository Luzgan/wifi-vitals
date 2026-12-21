import 'dart:math' as math;

import '../models/heatmap_point.dart';
import '../models/room.dart';

/// A straight wall between two points, in meters.
typedef Wall = ({double x1, double y1, double x2, double y2});

/// The walls around [rooms].
///
/// There is no wall between boxes that are parts of one room.
List<Wall> wallsOf(List<Room> rooms) {
  final walls = <Wall>[];
  for (final room in rooms) {
    final parts = rooms.where((o) => o != room && o.isPartOfSameRoomAs(room));

    // A part of an edge is a wall unless the same room goes on behind it.
    void horizontal(double y, bool Function(Room other) goesOn) {
      final gaps = [
        for (final o in parts)
          if (goesOn(o)) (o.left, o.right),
      ];
      for (final (from, to) in _without(room.left, room.right, gaps)) {
        walls.add((x1: from, y1: y, x2: to, y2: y));
      }
    }

    void vertical(double x, bool Function(Room other) goesOn) {
      final gaps = [
        for (final o in parts)
          if (goesOn(o)) (o.bottom, o.top),
      ];
      for (final (from, to) in _without(room.bottom, room.top, gaps)) {
        walls.add((x1: x, y1: from, x2: x, y2: to));
      }
    }

    horizontal(
        room.bottom, (o) => o.bottom < room.bottom && room.bottom <= o.top);
    horizontal(room.top, (o) => o.bottom <= room.top && room.top < o.top);
    vertical(room.left, (o) => o.left < room.left && room.left <= o.right);
    vertical(room.right, (o) => o.left <= room.right && room.right < o.right);
  }
  return walls;
}

/// The parts of [from]..[to] that are not covered by [gaps].
Iterable<(double, double)> _without(
  double from,
  double to,
  List<(double, double)> gaps,
) sync* {
  gaps.sort((a, b) => a.$1.compareTo(b.$1));
  var start = from;
  for (final (gapFrom, gapTo) in gaps) {
    if (gapTo <= start || gapFrom >= to) continue;
    if (gapFrom > start) yield (start, gapFrom);
    start = math.max(start, gapTo);
  }
  if (start < to) yield (start, to);
}

/// How many walls are between two places.
///
/// Neighboring rooms both have a wall where they meet, so walls closer
/// together than 0.2 m count as one.
int wallsBetween(double ax, double ay, double bx, double by, List<Wall> walls) {
  final dx = bx - ax;
  final dy = by - ay;
  final length = math.sqrt(dx * dx + dy * dy);
  final hits = <double>[];
  for (final wall in walls) {
    final ex = wall.x2 - wall.x1;
    final ey = wall.y2 - wall.y1;
    final cross = dx * ey - dy * ex;
    if (cross.abs() < 1e-12) continue; // the way runs along the wall
    final wx = wall.x1 - ax;
    final wy = wall.y1 - ay;
    final along = (wx * ey - wy * ex) / cross;
    final onWall = (wx * dy - wy * dx) / cross;
    if (along > 1e-9 && along < 1 - 1e-9 && onWall >= 0 && onWall <= 1) {
      hits.add(along * length);
    }
  }
  hits.sort();
  var count = 0;
  var last = double.negativeInfinity;
  for (final hit in hits) {
    if (hit - last > 0.2) count++;
    last = hit;
  }
  return count;
}

/// The boxes that belong together, one list per room.
List<List<Room>> joinRooms(List<Room> boxes) {
  final rooms = <List<Room>>[];
  for (final box in boxes) {
    final joined = [
      for (final room in rooms)
        if (room.any(box.isPartOfSameRoomAs)) room,
    ];
    rooms.removeWhere(joined.contains);
    rooms.add([for (final room in joined) ...room, box]);
  }
  return rooms;
}

/// Names of the rooms without a reading.
List<String> roomsWithoutReading(
  List<Room> boxes,
  List<HeatmapPoint> points,
) =>
    [
      for (final room in joinRooms(boxes))
        if (room.first.name.isNotEmpty &&
            !room.any((box) => points.any((p) => box.contains(p.x, p.y))))
          room.first.name,
    ];
