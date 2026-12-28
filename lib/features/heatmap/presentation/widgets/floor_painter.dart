import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/models/room_label.dart';
import '../../data/models/router_spot.dart';
import '../../data/services/floor_plan.dart';
import '../../data/services/free_places.dart';
import '../../data/services/signal_map.dart';
import 'map_view.dart';
import 'router_pin.dart';
import 'signal_color.dart';

const mapInk = Color(0xFF1A1A2E);
const mapBlue = Color(0xFF0099FF);

/// How large the dot of a reading is. Smaller on a plan that is far away.
double readingRadius(MapView view) => (view.scale * 0.24).clamp(3.5, 7.0);

/// Paints one floor: rooms, colors, walls, names, routers and readings.
class FloorPainter extends CustomPainter {
  final MapView view;
  final List<Room> rooms;
  final List<Wall> walls;
  final List<RoomLabel> labels;
  final List<HeatmapPoint> points;
  final List<RouterSpot> routers;

  /// The colors, and the area they belong to.
  final SignalMap signal;
  final ui.Image? colors;

  /// Whether the colors end at the outer walls. Not when something was
  /// measured outside of them, like on a balcony.
  final bool colorsOnlyInRooms;

  /// Whether the plan shows meters: a grid, and the size of every room.
  final bool showMeters;
  final int? selectedPoint;
  final int? selectedRouter;

  /// Whether routers cover the readings, and not the other way around.
  final bool routersOnTop;

  /// The room to measure in, marked with a blue line around it.
  final List<Room> marked;

  /// Whether [marked] is blue inside too, as long as it has no colors.
  final bool fillMarked;

  /// The room that is being changed. Its name is drawn between its dots.
  final int? changing;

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
    this.routers = const [],
    required this.signal,
    this.colors,
    this.colorsOnlyInRooms = false,
    this.showMeters = false,
    this.selectedPoint,
    this.selectedRouter,
    this.routersOnTop = false,
    this.marked = const [],
    this.fillMarked = false,
    this.changing,
    this.textScale = 1,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final room in rooms) {
      canvas.drawRect(roomRect(view, room), Paint()..color = Colors.white);
    }
    if (showMeters) _paintGrid(canvas, size);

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

    if (!routersOnTop) _paintRouters(canvas);
    final radius = readingRadius(view);
    for (final point in points) {
      final center = view.toCanvas(point.x, point.y);
      if (point.id != null && point.id == selectedPoint) {
        canvas.drawCircle(center, radius + (point.connected ? 4 : 6),
            Paint()..color = mapBlue);
      }
      drawReading(canvas, center, point, radius: radius);
    }
    if (routersOnTop) _paintRouters(canvas);
  }

  void _paintRouters(Canvas canvas) {
    // The selected one is on top of the others.
    for (final selected in [false, true]) {
      for (final router in routers) {
        if ((router.id == selectedRouter) != selected) continue;
        RouterPin.at(view, router.x, router.y)
            .paint(canvas, selected: selected);
      }
    }
  }

  /// A line every meter and a fainter one every half meter.
  void _paintGrid(Canvas canvas, Size size) {
    // Far out, so many lines would be a gray surface.
    final step = view.scale < 12
        ? 5.0
        : view.scale < 22
            ? 1.0
            : 0.5;
    Paint line(int i) => Paint()
      ..color = mapInk.withValues(alpha: step == 0.5 && i.isOdd ? 0.045 : 0.1)
      ..strokeWidth = 1;
    final from = view.toPlan(Offset(0, size.height)) / step;
    final to = view.toPlan(Offset(size.width, 0)) / step;
    for (var i = from.dx.ceil(); i <= to.dx; i++) {
      final dx = view.toCanvas(i * step, 0).dx;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), line(i));
    }
    for (var i = from.dy.ceil(); i <= to.dy; i++) {
      final dy = view.toCanvas(0, i * step).dy;
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), line(i));
    }
  }

  /// Write every name that has space in its room. One that does not fit, or
  /// would cover a reading or a router, is left out until the plan is larger.
  void _paintNames(Canvas canvas) {
    for (final boxes in joinRooms(rooms)) {
      final largest = boxes.reduce((a, b) => b.area > a.area ? b : a);
      for (final box in showMeters ? boxes : [largest]) {
        if (changing != null && box.id == changing) continue;
        final name = box == largest ? box.name : '';
        final size = showMeters ? _sizeOnPlan(box) : null;
        final rect = roomRect(view, box).deflate(6);
        if (rect.width <= 0 || rect.height <= 0) continue;
        final text = _fitting(name, size, rect.size);
        if (text == null) continue;
        final at = _placeFor(text, rect);
        if (at != null) text.paint(canvas, at);
        text.dispose();
      }
    }
    for (final label in labels) {
      final text = nameText(label.name, textScale)..layout();
      text.paint(canvas, view.toCanvas(label.x, label.y));
      text.dispose();
    }
  }

  /// The name with the size below it, or what of it fits into [space].
  TextPainter? _fitting(String name, String? size, Size space) {
    for (final (name, size) in [(name, size), (name, null), ('', size)]) {
      if (name.isEmpty && size == null) continue;
      final widest = math.max(
          longestWord(name, textScale), longestWord(size ?? '', textScale));
      if (widest > space.width) continue;
      final text = nameText(name, textScale, size: size)
        ..layout(maxWidth: space.width);
      if (text.height <= space.height) return text;
      text.dispose();
    }
    return null;
  }

  /// Where [text] fits into [rect]: at the top, or else at the bottom.
  Offset? _placeFor(TextPainter text, Rect rect) {
    final away = readingRadius(view) + 2;
    for (final at in [
      rect.topLeft,
      rect.bottomLeft - Offset(0, text.height),
    ]) {
      final box = at & text.size;
      final isFree = !points.any((p) =>
              box.inflate(away).contains(view.toCanvas(p.x, p.y))) &&
          !routers.any((r) =>
              RouterPin.at(view, r.x, r.y).body.inflate(3).overlaps(box));
      if (isFree) return at;
    }
    return null;
  }

  @override
  bool shouldRepaint(FloorPainter old) =>
      old.view != view ||
      old.rooms != rooms ||
      old.walls != walls ||
      old.labels != labels ||
      old.points != points ||
      !listEquals(old.routers, routers) ||
      old.signal != signal ||
      old.colors != colors ||
      old.colorsOnlyInRooms != colorsOnlyInRooms ||
      old.showMeters != showMeters ||
      old.selectedPoint != selectedPoint ||
      old.selectedRouter != selectedRouter ||
      old.routersOnTop != routersOnTop ||
      old.fillMarked != fillMarked ||
      old.changing != changing ||
      old.textScale != textScale ||
      !listEquals(old.marked, marked);
}

/// The name of a room and its [size] below it, readable on every color.
TextPainter nameText(String name, double scale,
        {String? size, bool open = false}) =>
    TextPainter(
      text: TextSpan(
        text: name,
        children: [
          if (size != null)
            TextSpan(
              text: name.isEmpty ? size : '\n$size',
              style: open
                  ? const TextStyle(
                      color: Color(0xFF007ACC), fontWeight: FontWeight.w700)
                  : TextStyle(
                      fontSize: 12 * scale,
                      color: mapInk.withValues(alpha: 0.7),
                      fontWeight: FontWeight.w500),
            ),
        ],
        style: TextStyle(
          fontFamily: appFontFamily,
          fontSize: 13 * scale,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: mapInk,
          shadows: const [
            Shadow(color: Colors.white, blurRadius: 3),
            Shadow(color: Colors.white, blurRadius: 3),
            Shadow(color: Colors.white, blurRadius: 3),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    );

/// How wide a room has to be so that no word of its name is broken. The text
/// itself does not tell: a broken word counts as several short ones.
double longestWord(String name, double scale) {
  var longest = 0.0;
  for (final word in name.split(' ')) {
    final text = nameText(word, scale)..layout();
    longest = math.max(longest, text.width);
    text.dispose();
  }
  return longest;
}

Rect roomRect(MapView view, Room room) => Rect.fromPoints(
    view.toCanvas(room.left, room.top), view.toCanvas(room.right, room.bottom));

/// Paints what changes under the finger: the room or the router being moved,
/// and the place being measured.
class FloorOverlayPainter extends CustomPainter {
  final MapView view;
  final Room? room;
  final RouterSpot? router;

  final Offset? measuringAt;

  /// From 0 to 1.
  final double progress;

  /// How many seconds are left.
  final int secondsLeft;

  final double textScale;

  const FloorOverlayPainter({
    required this.view,
    this.room,
    this.router,
    this.measuringAt,
    this.progress = 0,
    this.secondsLeft = 0,
    this.textScale = 1,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final room = this.room;
    if (room != null) {
      final rect = roomRect(view, room);
      canvas.drawRect(rect, Paint()..color = Colors.white.withValues(alpha: 0.6));
      canvas.drawRect(rect, Paint()..color = mapBlue.withValues(alpha: 0.12));
      canvas.drawRect(
        rect,
        Paint()
          ..color = mapBlue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      _paintName(canvas, room, rect);
      for (final (dot, _) in sideDots(rect)) {
        canvas.drawCircle(dot, 13, Paint()..color = mapBlue);
        canvas.drawCircle(dot, 11, Paint()..color = Colors.white);
        canvas.drawCircle(dot, 8, Paint()..color = mapBlue);
      }
    }

    final router = this.router;
    if (router != null) {
      RouterPin.at(view, router.x, router.y).paint(canvas, selected: true);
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
  }

  /// The name and the size in the middle, between the dots. What does not fit
  /// is left out.
  void _paintName(Canvas canvas, Room room, Rect rect) {
    final size = _sizeOnPlan(room);
    for (final (name, size) in [
      (room.name, size),
      ('', size),
      (room.name, null),
    ]) {
      final wide = longestWord(name, textScale) <= rect.width - 12 &&
          longestWord(size ?? '', textScale) <= rect.width - 30;
      if (!wide) continue;
      final text = nameText(name, textScale, size: size, open: true)
        ..textAlign = TextAlign.center
        ..layout(maxWidth: rect.width - 12);
      final fits = text.height <= rect.height - 34;
      if (fits) {
        text.paint(canvas,
            Offset(rect.center.dx - text.width / 2, rect.top + 17));
      }
      text.dispose();
      if (fits) return;
    }
  }

  static void _paintCentered(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
            fontFamily: appFontFamily, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
        canvas, center - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(FloorOverlayPainter old) =>
      old.view != view ||
      old.room != room ||
      old.router != router ||
      old.measuringAt != measuringAt ||
      old.progress != progress ||
      old.secondsLeft != secondsLeft ||
      old.textScale != textScale;
}

/// The dots on the sides of a room, to drag its walls.
List<(Offset, WallSide)> sideDots(Rect rect) => [
      (rect.centerRight, WallSide.right),
      (rect.bottomCenter, WallSide.below),
      (rect.centerLeft, WallSide.left),
      (rect.topCenter, WallSide.above),
    ];

/// Size of a room as text, like "4 × 3.5 m".
String roomSize(Room room) {
  String meters(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '${meters(room.width)} × ${meters(room.height)} m';
}

/// The same, but it never breaks into two lines.
String _sizeOnPlan(Room room) => roomSize(room).replaceAll(' ', '\u00A0');
