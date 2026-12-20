import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../data/models/heatmap_point.dart';
import 'signal_color.dart';

/// Paints the path while a survey is being recorded, colored by signal.
///
/// The current position is a blue dot in the middle of the canvas, with a line
/// for the direction and a circle for the accuracy.
class PathPainter extends CustomPainter {
  final List<HeatmapPoint> points;
  final double currentX;
  final double currentY;
  final double headingDeg;
  final bool showCurrentPosition;

  /// How far the real position may be from the shown one, in meters.
  final double accuracyRadius;

  PathPainter({
    required this.points,
    this.currentX = 0,
    this.currentY = 0,
    this.headingDeg = 0,
    this.showCurrentPosition = true,
    this.accuracyRadius = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty && !showCurrentPosition) return;

    // Compute viewport centered on current position
    final vp = computeViewport(
      size: size,
      points: points,
      currentX: currentX,
      currentY: currentY,
    );
    // y grows to the north on the map and downwards on the canvas.
    Offset toCanvas(double x, double y) =>
        Offset(x * vp.scale + vp.offsetX, -y * vp.scale + vp.offsetY);

    // Draw path segments
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];

      final p1 = toCanvas(prev.x, prev.y);
      final p2 = toCanvas(curr.x, curr.y);

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = pointColor(curr)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }

    // Draw measurement dots
    for (final p in points) {
      drawReading(canvas, toCanvas(p.x, p.y), p, radius: 3);
    }

    // Draw start marker
    if (points.isNotEmpty) {
      final start = toCanvas(points.first.x, points.first.y);
      canvas.drawCircle(start, 6, Paint()..color = Colors.white);
      canvas.drawCircle(
        start,
        6,
        Paint()
          ..color = const Color(0xFF0099FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // Draw current position
    if (showCurrentPosition) {
      final pos = toCanvas(currentX, currentY);

      // Heading indicator (line from center outward)
      final headingRad = headingDeg * math.pi / 180;
      final hx = pos.dx + 16 * math.sin(headingRad);
      final hy = pos.dy - 16 * math.cos(headingRad);
      canvas.drawLine(
        pos,
        Offset(hx, hy),
        Paint()
          ..color = const Color(0xFF0099FF).withValues(alpha: 0.5)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );

      // Accuracy circle (drawn behind the dot)
      if (accuracyRadius > 0) {
        final radiusPx = accuracyRadius * vp.scale;
        // Only draw if at least a few pixels — avoid sub-pixel rendering
        if (radiusPx > 3) {
          canvas.drawCircle(
            pos,
            radiusPx,
            Paint()
              ..color = const Color(0xFF0099FF).withValues(alpha: 0.08)
              ..style = PaintingStyle.fill,
          );
          canvas.drawCircle(
            pos,
            radiusPx,
            Paint()
              ..color = const Color(0xFF0099FF).withValues(alpha: 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1,
          );
        }
      }

      // Blue dot
      canvas.drawCircle(
        pos,
        7,
        Paint()..color = const Color(0xFF0099FF),
      );
      canvas.drawCircle(
        pos,
        7,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  /// Compute viewport transform: center on (currentX, currentY) with zoom
  /// that keeps all points visible plus proportional margins.
  @visibleForTesting
  static ({double scale, double offsetX, double offsetY}) computeViewport({
    required Size size,
    required List<HeatmapPoint> points,
    required double currentX,
    required double currentY,
  }) {
    // 1. Find max distance from current position to any recorded point
    double maxDist = 2.0; // minimum visible range (meters)
    for (final p in points) {
      final dx = p.x - currentX;
      final dy = p.y - currentY;
      final dist = math.sqrt(dx * dx + dy * dy);
      maxDist = math.max(maxDist, dist);
    }

    // 2. Add proportional margin (grows with distance)
    final margin = math.max(2.0, maxDist * 0.15);
    final visibleRange = maxDist + margin;

    // 3. Scale: fit visibleRange into half the smallest canvas dimension
    final halfSize = math.min(size.width, size.height) / 2;
    final s = halfSize / visibleRange;

    // 4. Center on current position
    //    _toCanvas uses: Offset(x * scale + offsetX, -y * scale + offsetY)
    //    We want currentX → size.width/2 and currentY → size.height/2:
    //      currentX * s + offX = size.width / 2
    //      -currentY * s + offY = size.height / 2
    final offX = size.width / 2 - currentX * s;
    final offY = size.height / 2 + currentY * s;

    return (scale: s, offsetX: offX, offsetY: offY);
  }

  @override
  bool shouldRepaint(PathPainter old) => true;
}
