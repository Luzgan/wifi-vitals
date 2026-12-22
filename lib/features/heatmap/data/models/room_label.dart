/// A name placed on a map from before version 1.1. Rooms replaced them.
class RoomLabel {
  final int? id;
  final String mapId;
  final double x;
  final double y;
  final String name;

  const RoomLabel({
    this.id,
    required this.mapId,
    required this.x,
    required this.y,
    required this.name,
  });

  Map<String, dynamic> toMap() => {
        'mapId': mapId,
        'x': x,
        'y': y,
        'name': name,
      };

  factory RoomLabel.fromMap(Map<String, dynamic> map) {
    return RoomLabel(
      id: map['id'] as int?,
      mapId: map['mapId'] as String,
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      name: map['name'] as String,
    );
  }
}
