/// The plan of a home with a name. Floors and rooms belong to it, and any
/// number of surveys.
class SurveyMap {
  final String id;
  final String name;
  final DateTime createdAt;

  const SurveyMap({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
      };

  factory SurveyMap.fromMap(Map<String, dynamic> map) => SurveyMap(
        id: map['id'] as String,
        name: map['name'] as String,
        createdAt: DateTime.parse(map['createdAt'] as String),
      );
}
