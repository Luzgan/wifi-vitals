import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/room_label.dart';
import '../../data/services/floor_plan.dart';
import '../../data/services/signal_map.dart';
import 'map_view.dart';
import 'signal_color.dart';

const mapInk = Color(0xFF1A1A2E);
const mapBlue = Color(0xFF0099FF);

/// Paints one floor: rooms, colors, walls, readings and names.
class FloorPainter extends CustomPainter {
  final MapView view;
  final List<Room> rooms;
  final List<Wall> walls;
  final List<RoomLabel> labels;
  final List<HeatmapPoint> points;

  /// The colors, and the area they belong to.
  final SignalMap signal;
  final ui.Image? colors;

  /// Whether the colors end at the outer walls. Not when something was
  /// measured outside of them, like on a balcony.
  final bool colorsOnlyInRooms;

  /// Lines one meter apart, as a help for drawing.
  final bool showGrid;
  final int? selectedPoint;

  /// How strong the colors are where the signal is fully known.
  static const _opacity = 0.6;

  const FloorPainter({
    required this.view,
    this.rooms = const [],
    this.walls = const [],
    this.labels = const [],
    this.points = const [],
    required this.signal,
    this.colors,
    this.colorsOnlyInRooms = false,
    this.showGrid = false,
    this.selectedPoint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final room in rooms) {
      canvas.drawRect(roomRect(view, room), Paint()..color = Colors.white);
    }
    if (showGrid) _paintGrid(canvas, size);

    final image = colors;
    if (image != null) {
      canvas.save();
      if (colorsOnlyInRooms) {
        final inside = Path();
        for (final room in rooms) {
          inside.addRect(roomRect(view, room));
        }
        canvas.clipPath(inside);
      }
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromPoints(view.toCanvas(signal.left, signal.top),
            view.toCanvas(signal.right, signal.bottom)),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(0xFF000000).withValues(alpha: _opacity),
      );
      canvas.restore();
    }

    final wallPaint = Paint()
      // Solid, because neighboring rooms draw the wall between them twice.
      ..color = const Color(0xFF45455C)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.square;
    for (final wall in walls) {
      canvas.drawLine(view.toCanvas(wall.x1, wall.y1),
          view.toCanvas(wall.x2, wall.y2), wallPaint);
    }

    _paintNames(canvas);

    for (final point in points) {
      final center = view.toCanvas(point.x, point.y);
      if (point.id != null && point.id == selectedPoint) {
        canvas.drawCircle(
            center, 15, Paint()..color = mapBlue.withValues(alpha: 0.25));
        canvas.drawCircle(
          center,
          15,
          Paint()
            ..color = mapBlue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      drawReading(canvas, center, point, radius: 6);
    }
  }

  void _paintGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = mapInk.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    // Far out, one line per meter would be a gray surface.
    final step = view.scale < 12 ? 5 : 1;
    final from = view.toPlan(Offset(0, size.height));
    final to = view.toPlan(Offset(size.width, 0));
    for (var x = (from.dx / step).ceil() * step; x <= to.dx; x += step) {
      final dx = view.toCanvas(x.toDouble(), 0).dx;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paint);
    }
    for (var y = (from.dy / step).ceil() * step; y <= to.dy; y += step) {
      final dy = view.toCanvas(0, y.toDouble()).dy;
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), paint);
    }
  }

  void _paintNames(Canvas canvas) {
    for (final boxes in joinRooms(rooms)) {
      final largest = boxes.reduce((a, b) => b.area > a.area ? b : a);
      if (largest.name.isEmpty) continue;
      final rect = roomRect(view, largest).deflate(6);
      if (rect.width < 16 || rect.height < 14) continue;
      _paintText(canvas, largest.name, rect.topLeft, maxWidth: rect.width);
    }
    for (final label in labels) {
      _paintText(canvas, label.name, view.toCanvas(label.x, label.y));
    }
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset at, {
    double maxWidth = double.infinity,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontFamily: appFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: mapInk,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, at);
    painter.dispose();
  }

  @override
  bool shouldRepaint(FloorPainter old) =>
      old.view != view ||
      old.rooms != rooms ||
      old.walls != walls ||
      old.labels != labels ||
      old.points != points ||
      old.signal != signal ||
      old.colors != colors ||
      old.colorsOnlyInRooms != colorsOnlyInRooms ||
      old.showGrid != showGrid ||
      old.selectedPoint != selectedPoint;
}

Rect roomRect(MapView view, Room room) => Rect.fromPoints(
    view.toCanvas(room.left, room.top), view.toCanvas(room.right, room.bottom));

/// Paints what changes under the finger: the room being drawn or changed, and
/// the place being measured.
class FloorOverlayPainter extends CustomPainter {
  final MapView view;
  final Room? room;

  /// Whether [room] is selected and shows handles, or is just being drawn.
  final bool handles;
  final Offset? measuringAt;

  /// From 0 to 1.
  final double progress;

  static const handleRadius = 9.0;

  const FloorOverlayPainter({
    required this.view,
    this.room,
    this.handles = false,
    this.measuringAt,
    this.progress = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final room = this.room;
    if (room != null) {
      final rect = roomRect(view, room);
      canvas.drawRect(rect, Paint()..color = mapBlue.withValues(alpha: 0.12));
      canvas.drawRect(
        rect,
        Paint()
          ..color = mapBlue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      if (handles) {
        for (final corner in [
          rect.topLeft,
          rect.topRight,
          rect.bottomLeft,
          rect.bottomRight,
        ]) {
          canvas.drawCircle(
              corner, handleRadius, Paint()..color = Colors.white);
          canvas.drawCircle(
            corner,
            handleRadius,
            Paint()
              ..color = mapBlue
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
        }
      }
      _paintSize(canvas, size, rect, room);
    }

    final at = measuringAt;
    if (at != null) {
      final center = view.toCanvas(at.dx, at.dy);
      const radius = 24.0;
      canvas.drawCircle(center, radius, Paint()..color = Colors.white);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = mapBlue.withValues(alpha: 0.2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -3.14159 / 2,
        2 * 3.14159 * progress,
        false,
        Paint()
          ..color = mapBlue
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 6,
      );
      canvas.drawCircle(center, 6, Paint()..color = mapBlue);
    }
  }

  void _paintSize(Canvas canvas, Size size, Rect rect, Room room) {
    final painter = TextPainter(
      text: TextSpan(
        text: roomSize(room),
        style: const TextStyle(
          fontFamily: appFontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Above the room, or inside when there is no space.
    final width = painter.width + 16;
    final height = painter.height + 8;
    final top = rect.top - height - 14;
    final box = Rect.fromLTWH(
      (rect.center.dx - width / 2)
          .clamp(4.0, (size.width - width - 4).clamp(4.0, double.infinity)),
      top < 4 ? rect.top + 14 : top,
      width,
      height,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(6)),
        Paint()..color = mapBlue);
    painter.paint(canvas, box.topLeft + const Offset(8, 4));
    painter.dispose();
  }

  @override
  bool shouldRepaint(FloorOverlayPainter old) =>
      old.view != view ||
      old.room != room ||
      old.handles != handles ||
      old.measuringAt != measuringAt ||
      old.progress != progress;
}

/// Size of a room as text, like "4 × 3.5 m".
String roomSize(Room room) {
  String meters(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '${meters(room.width)} × ${meters(room.height)} m';
}
