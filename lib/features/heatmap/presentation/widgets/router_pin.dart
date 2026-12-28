import 'package:material_ui/material_ui.dart';

import 'floor_painter.dart' show mapBlue, mapInk;
import 'map_view.dart';
import 'survey_parts.dart' show actionBlue;

/// Draws a router with its antenna, in a square of 24.
void _drawRouter(Canvas canvas, Color color, double stroke) {
  final line = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas.drawRRect(
      RRect.fromLTRBR(3, 14, 21, 20, const Radius.circular(1)), line);
  canvas.drawLine(const Offset(16, 14), const Offset(16, 9.5), line);
  canvas.drawPath(
      Path()
        ..moveTo(13.6, 7)
        ..arcToPoint(const Offset(18.4, 7), radius: const Radius.circular(3.4))
        ..moveTo(11.4, 4.6)
        ..arcToPoint(const Offset(20.6, 4.6),
            radius: const Radius.circular(6.5)),
      line);
  final light = Paint()..color = color;
  for (final x in [7.0, 10.5]) {
    canvas.drawCircle(Offset(x, 17), stroke / 2, light);
  }
}

/// The router of the pins as an icon.
class RouterIcon extends StatelessWidget {
  final double size;
  final Color color;
  const RouterIcon({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _RouterPainter(color));
}

class _RouterPainter extends CustomPainter {
  final Color color;
  const _RouterPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    _drawRouter(canvas, color, 2.1);
  }

  @override
  bool shouldRepaint(_RouterPainter old) => old.color != color;
}

/// A router on the plan: a pin, and its tip is where the router stands.
///
/// Close to the upper edge there is no space above the tip, so the pin hangs
/// below it.
class RouterPin {
  final Offset tip;

  /// The pin is drawn 40 wide and 46 high, and then made this large.
  final double _scale;
  final bool _below;

  RouterPin._(this.tip, this._scale) : _below = tip.dy < 46 * _scale;

  factory RouterPin.at(MapView view, double x, double y) => RouterPin._(
      view.toCanvas(x, y), (view.scale * 0.95).clamp(20.0, 30.0) / 32);

  static final _shape = Path.combine(
    PathOperation.union,
    Path()
      ..addRRect(RRect.fromLTRBR(-15, -38, 15, -9, const Radius.circular(7))),
    Path()
      ..addPolygon(
          const [Offset(-4.5, -9.5), Offset(4.5, -9.5), Offset.zero], true),
  );

  /// The part with the picture of the router.
  Rect get body => Rect.fromCenter(
        center: tip + Offset(0, _below ? 23.5 : -23.5) * _scale,
        width: 30 * _scale,
        height: 29 * _scale,
      );

  void paint(Canvas canvas, {bool selected = false}) {
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.scale(_scale);

    canvas.save();
    if (_below) canvas.scale(1, -1);
    Paint line(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
        _shape,
        selected
            ? line(mapBlue, 10)
            : line(mapInk.withValues(alpha: 0.19), 5));
    canvas.drawPath(_shape, Paint()..color = actionBlue);
    canvas.drawPath(_shape, line(Colors.white, 2.4));
    canvas.restore();

    canvas.translate(-10.8, _below ? 14 : -34.8);
    canvas.scale(0.9);
    _drawRouter(canvas, Colors.white, 2.3);
    canvas.restore();
  }
}
