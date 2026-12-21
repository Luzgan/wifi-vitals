/// A wall drawn in a survey from before version 1.1. Rooms replaced them.
class WallSegment {
  final int? id;
  final String sessionId;
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  const WallSegment({
    this.id,
    required this.sessionId,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'x1': x1,
        'y1': y1,
        'x2': x2,
        'y2': y2,
      };

  factory WallSegment.fromMap(Map<String, dynamic> map) {
    return WallSegment(
      id: map['id'] as int?,
      sessionId: map['sessionId'] as String,
      x1: (map['x1'] as num).toDouble(),
      y1: (map['y1'] as num).toDouble(),
      x2: (map['x2'] as num).toDouble(),
      y2: (map['y2'] as num).toDouble(),
    );
  }
}
