import 'dart:math' as math;

import '../models/room.dart';
import 'floor_plan.dart';

enum WallSide { right, below, left, above }

/// A place next to a room where another one fits, right at its wall.
class FreePlace {
  final Room beside;
  final WallSide side;

  /// The box a new room gets there, in meters.
  final double left;
  final double bottom;
  final double width;
  final double height;

  const FreePlace({
    required this.beside,
    required this.side,
    required this.left,
    required this.bottom,
    required this.width,
    required this.height,
  });

  /// The middle of the wall that both rooms will share.
  ({double x, double y}) get onWall => switch (side) {
        WallSide.right => (x: left, y: bottom + height / 2),
        WallSide.left => (x: left + width, y: bottom + height / 2),
        WallSide.above => (x: left + width / 2, y: bottom),
        WallSide.below => (x: left + width / 2, y: bottom + height),
      };
}

/// How deep a new room is, unless something is in the way, in meters.
const _depth = 3.0;

/// The longest wall that is offered in one piece, roughly, in meters.
const _longest = 4.5;

/// Every place where another room fits, those at the last room first.
///
/// A long wall has several, and a wall that is partly taken has one for each
/// free part. In front of it, [clear] meters have to be free.
List<FreePlace> freePlaces(List<Room> rooms, {double clear = 1}) => [
      for (final room in rooms.reversed)
        for (final side in WallSide.values)
          ..._placesAt(room, side, rooms, math.max(clear, 1)),
    ];

Iterable<FreePlace> _placesAt(
  Room room,
  WallSide side,
  List<Room> rooms,
  double clear,
) sync* {
  final upright = side == WallSide.right || side == WallSide.left;
  (double, double) along(Room r) =>
      upright ? (r.bottom, r.top) : (r.left, r.right);

  /// How far [other] is in front of the wall. Null when it is not.
  double? ahead(Room other) {
    final (goesFurther, distance) = switch (side) {
      WallSide.right => (other.right > room.right, other.left - room.right),
      WallSide.left => (other.left < room.left, room.left - other.right),
      WallSide.above => (other.top > room.top, other.bottom - room.top),
      WallSide.below => (other.bottom < room.bottom, room.bottom - other.top),
    };
    return goesFurther ? math.max(0, distance) : null;
  }

  final others = [
    for (final other in rooms)
      if (!identical(other, room))
        if (ahead(other) case final distance?) (along(other), distance),
  ];
  final (from, to) = along(room);
  final taken = [
    for (final (range, distance) in others)
      if (distance < clear) range,
  ];
  for (final (start, end) in partsWithout(from, to, taken)) {
    final length = end - start;
    if (length < 1) continue;
    final pieces = math.max(1, (length / _longest).round());
    double cut(int i) => (start + length * i / pieces).toHalfMeter();
    for (var i = 0; i < pieces; i++) {
      final a = cut(i), b = cut(i + 1);
      var depth = _depth;
      for (final ((otherFrom, otherTo), distance) in others) {
        if (otherFrom < b && otherTo > a) depth = math.min(depth, distance);
      }
      yield FreePlace(
        beside: room,
        side: side,
        left: switch (side) {
          WallSide.right => room.right,
          WallSide.left => room.left - depth,
          _ => a,
        },
        bottom: switch (side) {
          WallSide.above => room.top,
          WallSide.below => room.bottom - depth,
          _ => a,
        },
        width: upright ? depth : b - a,
        height: upright ? b - a : depth,
      );
    }
  }
}

extension HalfMeters on double {
  /// Rooms fall into place on every half meter.
  double toHalfMeter() => (this * 2).roundToDouble() / 2;
}

/// "Room 1", or the first number that is not taken yet.
String newRoomName(List<Room> others) {
  final taken = {for (final room in others) room.name};
  var number = 1;
  while (taken.contains('Room $number')) {
    number++;
  }
  return 'Room $number';
}
