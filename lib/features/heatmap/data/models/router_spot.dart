/// Where a router stood during a survey.
class RouterSpot {
  final int? id;
  final String sessionId;

  /// Level of the floor the router is on.
  final int floor;

  /// In meters, like the rooms.
  final double x;
  final double y;

  const RouterSpot({
    this.id,
    required this.sessionId,
    required this.floor,
    required this.x,
    required this.y,
  });

  RouterSpot copyWith({int? id, String? sessionId, double? x, double? y}) =>
      RouterSpot(
        id: id ?? this.id,
        sessionId: sessionId ?? this.sessionId,
        floor: floor,
        x: x ?? this.x,
        y: y ?? this.y,
      );

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'floor': floor,
        'x': x,
        'y': y,
      };

  factory RouterSpot.fromMap(Map<String, dynamic> map) => RouterSpot(
        id: map['id'] as int?,
        sessionId: map['sessionId'] as String,
        floor: map['floor'] as int,
        x: (map['x'] as num).toDouble(),
        y: (map['y'] as num).toDouble(),
      );
}
