import 'dart:math' as math;

/// A room on a floor plan: a box, in meters.
///
/// x grows to the right and y upwards. Boxes that touch and have the same name
/// are one room, which is how an L-shaped room is drawn.
class Room {
  final int? id;
  final String sessionId;

  /// Level of the floor the room is on.
  final int floor;
  final String name;
  final double left;
  final double bottom;
  final double width;
  final double height;

  const Room({
    this.id,
    required this.sessionId,
    required this.floor,
    this.name = '',
    required this.left,
    required this.bottom,
    required this.width,
    required this.height,
  });

  /// A room between two opposite corners.
  factory Room.between(
    double x1,
    double y1,
    double x2,
    double y2, {
    required String sessionId,
    required int floor,
  }) =>
      Room(
        sessionId: sessionId,
        floor: floor,
        left: math.min(x1, x2),
        bottom: math.min(y1, y2),
        width: (x1 - x2).abs(),
        height: (y1 - y2).abs(),
      );

  double get right => left + width;
  double get top => bottom + height;
  double get area => width * height;

  bool contains(double x, double y) =>
      x >= left && x <= right && y >= bottom && y <= top;

  /// Whether the boxes share a part of an edge or overlap. Meeting only in a
  /// corner is not enough.
  bool touches(Room other) {
    final overX = math.min(right, other.right) - math.max(left, other.left);
    final overY = math.min(top, other.top) - math.max(bottom, other.bottom);
    return overX >= 0 && overY >= 0 && (overX > 0 || overY > 0);
  }

  /// Whether this box and [other] are parts of one room.
  bool isPartOfSameRoomAs(Room other) =>
      name.isNotEmpty &&
      name.toLowerCase() == other.name.toLowerCase() &&
      touches(other);

  Room copyWith({
    int? id,
    String? name,
    double? left,
    double? bottom,
    double? width,
    double? height,
  }) =>
      Room(
        id: id ?? this.id,
        sessionId: sessionId,
        floor: floor,
        name: name ?? this.name,
        left: left ?? this.left,
        bottom: bottom ?? this.bottom,
        width: width ?? this.width,
        height: height ?? this.height,
      );

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'floor': floor,
        'name': name,
        'x': left,
        'y': bottom,
        'width': width,
        'height': height,
      };

  factory Room.fromMap(Map<String, dynamic> map) => Room(
        id: map['id'] as int?,
        sessionId: map['sessionId'] as String,
        floor: map['floor'] as int,
        name: map['name'] as String,
        left: (map['x'] as num).toDouble(),
        bottom: (map['y'] as num).toDouble(),
        width: (map['width'] as num).toDouble(),
        height: (map['height'] as num).toDouble(),
      );
}
