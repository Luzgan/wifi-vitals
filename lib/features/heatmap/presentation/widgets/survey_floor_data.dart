import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/room_label.dart';
import '../../data/services/floor_plan.dart';
import '../../data/services/signal_map.dart';
import '../../providers/survey_controller.dart';
import 'map_view.dart';

/// Everything that is drawn for one floor.
class FloorData {
  final List<Room> rooms;
  final List<Wall> walls;
  final List<RoomLabel> labels;
  final List<HeatmapPoint> points;
  final SignalMap signal;

  /// Whether every reading was taken inside a room.
  final bool measuredOnlyInRooms;

  /// Null when the floor is empty.
  final MapBounds? bounds;

  const FloorData._({
    required this.rooms,
    required this.walls,
    required this.labels,
    required this.points,
    required this.signal,
    required this.measuredOnlyInRooms,
    required this.bounds,
  });

  factory FloorData.of(SurveyState survey, int level) {
    final rooms = survey.roomsOn(level);
    final points = survey.pointsOn(level);
    final oldWalls = survey.oldWallsOn(level);
    final labels = survey.oldLabelsOn(level);
    final walls = [
      ...wallsOf(rooms),
      for (final w in oldWalls) (x1: w.x1, y1: w.y1, x2: w.x2, y2: w.y2),
    ];
    return FloorData._(
      rooms: rooms,
      walls: walls,
      labels: labels,
      points: points,
      signal: SignalSpread.compute(points, walls: walls),
      measuredOnlyInRooms: points
          .every((p) => rooms.any((room) => room.contains(p.x, p.y))),
      bounds: boundsOf(
        rooms: rooms,
        // Those in a room do not need more space than the room.
        points: points
            .where((p) => !rooms.any((room) => room.contains(p.x, p.y)))
            .toList(),
        walls: oldWalls,
        labels: labels,
      ),
    );
  }
}
