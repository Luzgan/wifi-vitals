/// A floor of a home.
class SurveyFloor {
  final String sessionId;

  /// 0 for the first floor drawn, 1 for the one above it, -1 for the one
  /// below. Rooms and readings refer to it.
  final int level;
  final String name;

  const SurveyFloor({
    required this.sessionId,
    required this.level,
    required this.name,
  });

  SurveyFloor.named(this.sessionId, this.level) : name = defaultName(level);

  static String defaultName(int level) => switch (level) {
        0 => 'Ground floor',
        -1 => 'Basement',
        < 0 => 'Basement ${-level}',
        _ => '$level${_ending(level)} floor',
      };

  static String _ending(int number) => switch (number % 100) {
        11 || 12 || 13 => 'th',
        _ => switch (number % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' },
      };

  Map<String, dynamic> toMap() =>
      {'sessionId': sessionId, 'level': level, 'name': name};

  factory SurveyFloor.fromMap(Map<String, dynamic> map) => SurveyFloor(
        sessionId: map['sessionId'] as String,
        level: map['level'] as int,
        name: map['name'] as String,
      );
}
