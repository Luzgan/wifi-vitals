class HeatmapSession {
  final String id;
  final String name;
  final DateTime createdAt;
  final int pointCount;

  const HeatmapSession({
    required this.id,
    required this.name,
    required this.createdAt,
    this.pointCount = 0,
  });

  HeatmapSession copyWith({
    String? name,
    int? pointCount,
  }) {
    return HeatmapSession(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      pointCount: pointCount ?? this.pointCount,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
      };

  factory HeatmapSession.fromMap(Map<String, dynamic> map,
      {int pointCount = 0}) {
    return HeatmapSession(
      id: map['id'] as String,
      name: map['name'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      pointCount: pointCount,
    );
  }
}
