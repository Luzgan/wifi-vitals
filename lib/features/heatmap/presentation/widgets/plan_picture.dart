import 'package:material_ui/material_ui.dart';

import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/wall_segment.dart';
import '../../data/services/floor_plan.dart';
import '../../data/services/survey_guide.dart';
import 'floor_painter.dart';
import 'map_view.dart';
import 'signal_color.dart';

/// The floor that a small picture shows: the ground floor, or else the closest
/// one with something on it.
int pictureFloor(List<Room> rooms, [List<HeatmapPoint> points = const []]) {
  final levels = points.isNotEmpty
      ? points.map((p) => p.floor)
      : rooms.map((r) => r.floor);
  return levels.isEmpty
      ? 0
      : levels.reduce((a, b) => b.abs() < a.abs() ? b : a);
}

/// A small picture of one floor. Every measured room has the color of its
/// average signal.
class PlanPicture extends StatelessWidget {
  final int floor;

  /// Of all floors.
  final List<Room> rooms;
  final List<HeatmapPoint> points;

  /// From maps made before version 1.1, always on floor 0.
  final List<WallSegment> oldWalls;

  final double? width;
  final double height;

  const PlanPicture({
    super.key,
    required this.floor,
    required this.rooms,
    this.points = const [],
    this.oldWalls = const [],
    this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFFF0F1F5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: CustomPaint(
          painter: _PicturePainter(
            rooms: rooms.where((r) => r.floor == floor).toList(),
            points: points.where((p) => p.floor == floor).toList(),
            oldWalls: floor == 0 ? oldWalls : const [],
          ),
        ),
      ),
    );
  }
}

class _PicturePainter extends CustomPainter {
  final List<Room> rooms;
  final List<HeatmapPoint> points;
  final List<WallSegment> oldWalls;

  const _PicturePainter({
    required this.rooms,
    required this.points,
    required this.oldWalls,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = boundsOf(
      rooms: rooms,
      // Readings are only drawn where no room can have their color.
      points: rooms.isEmpty ? points : const [],
      walls: oldWalls,
    );
    if (bounds == null) return;
    final view = MapView.fit(bounds, size, margin: 7);

    for (final room in joinRooms(rooms)) {
      final measured = [
        for (final point in points)
          if (readingsIn(room, [point]) > 0) point.rssi,
      ];
      for (final box in room) {
        final rect = roomRect(view, box);
        canvas.drawRect(rect, Paint()..color = Colors.white);
        if (measured.isEmpty) continue;
        final average = measured.reduce((a, b) => a + b) / measured.length;
        canvas.drawRect(rect,
            Paint()..color = signalColor(average).withValues(alpha: 0.6));
      }
    }

    final wall = Paint()
      ..color = const Color(0xFF45455C)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.square;
    for (final (:x1, :y1, :x2, :y2) in [
      ...wallsOf(rooms),
      for (final w in oldWalls) (x1: w.x1, y1: w.y1, x2: w.x2, y2: w.y2),
    ]) {
      canvas.drawLine(view.toCanvas(x1, y1), view.toCanvas(x2, y2), wall);
    }

    if (rooms.isNotEmpty) return;
    for (final point in points) {
      canvas.drawCircle(view.toCanvas(point.x, point.y), 3,
          Paint()..color = pointColor(point));
    }
  }

  // The lists are new ones for every build, and the picture is cheap.
  @override
  bool shouldRepaint(_PicturePainter old) => true;
}
