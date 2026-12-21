/// A name placed in a survey from before version 1.1. Rooms replaced them.
class RoomLabel {
  final int? id;
  final String sessionId;
  final double x;
  final double y;
  final String name;

  const RoomLabel({
    this.id,
    required this.sessionId,
    required this.x,
    required this.y,
    required this.name,
  });

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'x': x,
        'y': y,
        'name': name,
      };

  factory RoomLabel.fromMap(Map<String, dynamic> map) {
    return RoomLabel(
      id: map['id'] as int?,
      sessionId: map['sessionId'] as String,
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      name: map['name'] as String,
    );
  }
}
