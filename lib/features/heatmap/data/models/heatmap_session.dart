/// One survey: the readings that were taken on a map at one time, and where
/// the routers stood.
class HeatmapSession {
  final String id;
  final String mapId;
  final DateTime createdAt;

  /// Whether routers could already be placed when this survey was made. One
  /// without routers then really has none.
  final bool knowsRouters;

  const HeatmapSession({
    required this.id,
    required this.mapId,
    required this.createdAt,
    this.knowsRouters = true,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'mapId': mapId,
        'createdAt': createdAt.toIso8601String(),
        'knowsRouters': knowsRouters ? 1 : 0,
      };

  factory HeatmapSession.fromMap(Map<String, dynamic> map) => HeatmapSession(
        id: map['id'] as String,
        mapId: map['mapId'] as String,
        createdAt: DateTime.parse(map['createdAt'] as String),
        knowsRouters: map['knowsRouters'] == 1,
      );
}
