import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/models/heatmap_point.dart';

/// Paints the walked path on a canvas, each segment colored by RSSI.
///
/// Red = weak signal (-90 dBm), yellow = moderate (-65 dBm), green = strong (-40 dBm).
/// Current position shown as a pulsing blue dot with a heading indicator.
class PathPainter extends CustomPainter {
  final List<HeatmapPoint> points;
  final double currentX;
  final double currentY;
  final double headingDeg;
  final bool showCurrentPosition;

  /// Confidence radius in meters. Drawn as a translucent circle around the
  /// current position to visualize position uncertainty.
  final double confidenceRadius;

  /// Meters per pixel — computed from the data bounds to fit the canvas.
  late final double scale;
  late final double offsetX;
  late final double offsetY;

  PathPainter({
    required this.points,
    this.currentX = 0,
    this.currentY = 0,
    this.headingDeg = 0,
    this.showCurrentPosition = true,
    this.confidenceRadius = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty && !showCurrentPosition) return;

    // Compute bounds of all points + current position
    var minX = currentX, maxX = currentX, minY = currentY, maxY = currentY;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }

    // Add padding (2 meters on each side)
    const padding = 2.0;
    minX -= padding;
    maxX += padding;
    minY -= padding;
    maxY += padding;

    final rangeX = maxX - minX;
    final rangeY = maxY - minY;
    if (rangeX <= 0 && rangeY <= 0) {
      // Only one point — use a default scale
      scale = size.width / 10; // 10 meters across
      offsetX = size.width / 2;
      offsetY = size.height / 2;
    } else {
      // Fit to canvas maintaining aspect ratio
      final scaleX = rangeX > 0 ? size.width / rangeX : double.infinity;
      final scaleY = rangeY > 0 ? size.height / rangeY : double.infinity;
      scale = math.min(scaleX, scaleY);
      offsetX = (size.width - rangeX * scale) / 2 - minX * scale;
      offsetY = (size.height - rangeY * scale) / 2 - minY * scale;
    }

    // Draw path segments
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];

      final p1 = _toCanvas(prev.x, prev.y);
      final p2 = _toCanvas(curr.x, curr.y);

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = _rssiColor(curr.rssi)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }

    // Draw measurement dots
    for (final p in points) {
      final c = _toCanvas(p.x, p.y);
      canvas.drawCircle(
        c,
        3,
        Paint()..color = _rssiColor(p.rssi),
      );
      // White border
      canvas.drawCircle(
        c,
        3,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // Draw start marker
    if (points.isNotEmpty) {
      final start = _toCanvas(points.first.x, points.first.y);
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
      final pos = _toCanvas(currentX, currentY);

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

      // Confidence radius circle (drawn behind the dot)
      if (confidenceRadius > 0) {
        final radiusPx = confidenceRadius * scale;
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

  Offset _toCanvas(double x, double y) {
    // Flip y: in our coordinate system y=north (up), but canvas y goes down.
    return Offset(x * scale + offsetX, -y * scale + offsetY + 0);
  }

  /// Map RSSI to color: -90 dBm = red, -65 dBm = yellow, -40 dBm = green.
  Color _rssiColor(int rssi) {
    // Clamp to -90..-30 range
    final clamped = rssi.clamp(-90, -30);
    // Normalize to 0..1 (0 = worst, 1 = best)
    final t = (clamped - (-90)) / (-30 - (-90)); // 0..1

    if (t < 0.5) {
      // Red → Yellow
      final tt = t / 0.5;
      return Color.lerp(
        const Color(0xFFFF5252),
        const Color(0xFFFF9100),
        tt,
      )!;
    } else {
      // Yellow → Green
      final tt = (t - 0.5) / 0.5;
      return Color.lerp(
        const Color(0xFFFF9100),
        const Color(0xFF00C853),
        tt,
      )!;
    }
  }

  @override
  bool shouldRepaint(PathPainter old) => true;
}
