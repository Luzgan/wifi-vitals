/// One survey: the readings that were taken on a map at one time.
class HeatmapSession {
  final String id;
  final String mapId;
  final DateTime createdAt;

  const HeatmapSession({
    required this.id,
    required this.mapId,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'mapId': mapId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory HeatmapSession.fromMap(Map<String, dynamic> map) => HeatmapSession(
        id: map['id'] as String,
        mapId: map['mapId'] as String,
        createdAt: DateTime.parse(map['createdAt'] as String),
      );
}
