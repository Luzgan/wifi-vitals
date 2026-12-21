import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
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

/// How large the dot of a reading is. Smaller on a plan that is far away.
double readingRadius(MapView view) => (view.scale * 0.24).clamp(3.5, 7.0);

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

  /// The room to measure in, marked with a blue line around it.
  final List<Room> marked;

  /// Whether [marked] is blue inside too, as long as it has no colors.
  final bool fillMarked;

  /// Size of the names, 1 is the normal one.
  final double textScale;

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
    this.marked = const [],
    this.fillMarked = false,
    this.textScale = 1,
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

    if (fillMarked) {
      for (final box in marked) {
        canvas.drawRect(roomRect(view, box),
            Paint()..color = mapBlue.withValues(alpha: 0.13));
      }
    }
    final markPaint = Paint()
      ..color = mapBlue
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.square;
    for (final wall in wallsOf(marked)) {
      canvas.drawLine(view.toCanvas(wall.x1, wall.y1),
          view.toCanvas(wall.x2, wall.y2), markPaint);
    }

    _paintNames(canvas);

    final radius = readingRadius(view);
    for (final point in points) {
      final center = view.toCanvas(point.x, point.y);
      if (point.id != null && point.id == selectedPoint) {
        canvas.drawCircle(center, radius + (point.connected ? 4 : 6),
            Paint()..color = mapBlue);
      }
      drawReading(canvas, center, point, radius: radius);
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

  /// Write every name that has space in its room. One that does not fit, or
  /// would cover a reading, is left out until the plan is larger.
  void _paintNames(Canvas canvas) {
    for (final boxes in joinRooms(rooms)) {
      final largest = boxes.reduce((a, b) => b.area > a.area ? b : a);
      if (largest.name.isEmpty) continue;
      final rect = roomRect(view, largest).deflate(6);
      if (rect.width <= 0 || rect.height <= 0) continue;
      final text = _text(largest.name)..layout(maxWidth: rect.width);
      final at = _placeFor(text, rect);
      if (at != null) text.paint(canvas, at);
      text.dispose();
    }
    for (final label in labels) {
      final text = _text(label.name)..layout();
      text.paint(canvas, view.toCanvas(label.x, label.y));
      text.dispose();
    }
  }

  /// Where [text] fits into [rect]: at the top, or else at the bottom.
  Offset? _placeFor(TextPainter text, Rect rect) {
    // The longest word has to fit, or it would be broken.
    if (text.minIntrinsicWidth > rect.width || text.height > rect.height) {
      return null;
    }
    final away = readingRadius(view) + 2;
    for (final at in [
      rect.topLeft,
      rect.bottomLeft - Offset(0, text.height),
    ]) {
      final box = (at & text.size).inflate(away);
      if (!points.any((p) => box.contains(view.toCanvas(p.x, p.y)))) return at;
    }
    return null;
  }

  TextPainter _text(String text) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 13 * textScale,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: mapInk,
            // So that it can be read on every color.
            shadows: const [
              Shadow(color: Colors.white, blurRadius: 3),
              Shadow(color: Colors.white, blurRadius: 3),
              Shadow(color: Colors.white, blurRadius: 3),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      );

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
      old.selectedPoint != selectedPoint ||
      old.fillMarked != fillMarked ||
      old.textScale != textScale ||
      !listEquals(old.marked, marked);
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

  /// How many seconds are left.
  final int secondsLeft;

  /// Whether a box shows how to draw the first room.
  final bool showExample;
  final double textScale;

  static const handleRadius = 9.0;

  const FloorOverlayPainter({
    required this.view,
    this.room,
    this.handles = false,
    this.measuringAt,
    this.progress = 0,
    this.secondsLeft = 0,
    this.showExample = false,
    this.textScale = 1,
  });

  /// The box of the example, in meters.
  static const _example = (left: 2.5, bottom: 4.0, right: 7.5, top: 8.0);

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
      const radius = 25.0;
      final circle = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(center, radius, Paint()..color = const Color(0xFFCFE6F8));
      canvas.drawArc(circle, -math.pi / 2, 2 * math.pi * progress, true,
          Paint()..color = mapBlue);
      canvas.drawCircle(center, 17, Paint()..color = Colors.white);
      _paintCentered(canvas, '$secondsLeft', center,
          const TextStyle(fontSize: 16, color: mapInk));
    }

    if (showExample) {
      final box = Rect.fromPoints(
        view.toCanvas(_example.left, _example.top),
        view.toCanvas(_example.right, _example.bottom),
      );
      _paintDashes(canvas, box);
      _paintCentered(
        canvas,
        'Drag like this',
        box.center,
        TextStyle(fontSize: 15 * textScale, color: const Color(0xFF006BB3)),
        within: Size(box.width - 12, box.height - 12),
      );
    }
  }

  static void _paintCentered(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style, {
    Size within = Size.infinite,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
            fontFamily: appFontFamily, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: math.max(within.width, 1));
    // Broken words would not help anybody.
    if (painter.minIntrinsicWidth <= within.width &&
        painter.height <= within.height) {
      painter.paint(
          canvas, center - Offset(painter.width / 2, painter.height / 2));
    }
    painter.dispose();
  }

  static void _paintDashes(Canvas canvas, Rect box) {
    const dash = 9.0, gap = 6.0;
    final paint = Paint()
      ..color = mapBlue
      ..strokeWidth = 3;
    for (final (from, to) in [
      (box.topLeft, box.topRight),
      (box.topRight, box.bottomRight),
      (box.bottomRight, box.bottomLeft),
      (box.bottomLeft, box.topLeft),
    ]) {
      final length = (to - from).distance;
      final step = (to - from) / length;
      for (var at = 0.0; at < length; at += dash + gap) {
        canvas.drawLine(from + step * at,
            from + step * math.min(at + dash, length), paint);
      }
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
      old.progress != progress ||
      old.secondsLeft != secondsLeft ||
      old.showExample != showExample ||
      old.textScale != textScale;
}

/// Size of a room as text, like "4 × 3.5 m".
String roomSize(Room room) {
  String meters(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '${meters(room.width)} × ${meters(room.height)} m';
}
