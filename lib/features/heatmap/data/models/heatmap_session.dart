class HeatmapSession {
  final String id;
  final String name;
  final DateTime createdAt;
  final double stepLength;
  final int pointCount;

  const HeatmapSession({
    required this.id,
    required this.name,
    required this.createdAt,
    this.stepLength = 0.7,
    this.pointCount = 0,
  });

  HeatmapSession copyWith({
    String? name,
    double? stepLength,
    int? pointCount,
  }) {
    return HeatmapSession(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      stepLength: stepLength ?? this.stepLength,
      pointCount: pointCount ?? this.pointCount,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'stepLength': stepLength,
      };

  factory HeatmapSession.fromMap(Map<String, dynamic> map,
      {int pointCount = 0}) {
    return HeatmapSession(
      id: map['id'] as String,
      name: map['name'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      stepLength: (map['stepLength'] as num).toDouble(),
      pointCount: pointCount,
    );
  }
}
