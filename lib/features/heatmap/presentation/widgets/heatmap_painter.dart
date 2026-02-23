import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/models/heatmap_point.dart';
import '../../data/models/room_label.dart';
import '../../data/models/wall_segment.dart';
import '../../data/services/idw_service.dart';

/// Paints an IDW-interpolated heatmap overlay on the canvas.
///
/// Semi-transparent colored rectangles for each grid cell, with optional
/// measurement dots, path line, walls, room labels, and dead zone highlights.
class HeatmapPainter extends CustomPainter {
  final IdwGrid grid;
  final List<HeatmapPoint> points;
  final List<WallSegment> walls;
  final List<RoomLabel> labels;
  final bool showPath;
  final bool showDots;
  final bool showDeadZones;
  final double opacity;
  final int? draggingLabelId;
  final Set<int>? hiddenWallIds;

  HeatmapPainter({
    required this.grid,
    required this.points,
    this.walls = const [],
    this.labels = const [],
    this.showPath = true,
    this.showDots = true,
    this.showDeadZones = true,
    this.opacity = 0.55,
    this.draggingLabelId,
    this.hiddenWallIds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (grid.isEmpty) return;

    // Compute transform from world-space to canvas-space.
    const padding = 2.0; // meters
    final minX = grid.minX - padding;
    final maxX = grid.maxX + padding;
    final minY = grid.minY - padding;
    final maxY = grid.maxY + padding;

    final rangeX = maxX - minX;
    final rangeY = maxY - minY;

    late final double scale;
    late final double offX;
    late final double offY;

    if (rangeX <= 0 && rangeY <= 0) {
      scale = size.width / 10;
      offX = size.width / 2;
      offY = size.height / 2;
    } else {
      final scaleX = rangeX > 0 ? size.width / rangeX : double.infinity;
      final scaleY = rangeY > 0 ? size.height / rangeY : double.infinity;
      scale = math.min(scaleX, scaleY);
      offX = (size.width - rangeX * scale) / 2 - minX * scale;
      offY = (size.height - rangeY * scale) / 2 + maxY * scale;
    }

    Offset toCanvas(double x, double y) {
      return Offset(x * scale + offX, -y * scale + offY);
    }

    // ── Draw heatmap grid cells ──
    final cellW = (grid.maxX - grid.minX) / grid.cols;
    final cellH = (grid.maxY - grid.minY) / grid.rows;
    final cellPaint = Paint();

    for (var row = 0; row < grid.rows; row++) {
      for (var col = 0; col < grid.cols; col++) {
        final rssi = grid.valueAt(row, col);
        final color = _rssiColor(rssi.round()).withValues(alpha: opacity);

        final wx = grid.minX + col * cellW;
        final wy = grid.minY + row * cellH;

        final topLeft = toCanvas(wx, wy + cellH);
        final bottomRight = toCanvas(wx + cellW, wy);

        cellPaint.color = color;
        canvas.drawRect(Rect.fromPoints(topLeft, bottomRight), cellPaint);
      }
    }

    // ── Dead zone highlights (RSSI < -80 dBm) ──
    if (showDeadZones) {
      final deadPaint = Paint()
        ..color = const Color(0xFFFF5252).withValues(alpha: 0.15)
        ..style = PaintingStyle.fill;
      final deadBorder = Paint()
        ..color = const Color(0xFFFF5252).withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;

      for (final p in points) {
        if (p.rssi < -80) {
          final c = toCanvas(p.x, p.y);
          // Pulsing dead-zone circle
          canvas.drawCircle(c, 12, deadPaint);
          canvas.drawCircle(c, 12, deadBorder);
        }
      }
    }

    // ── Draw walls ──
    if (walls.isNotEmpty) {
      final wallPaint = Paint()
        ..color = const Color(0xFF1A1A2E).withValues(alpha: 0.7)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;

      for (final w in walls) {
        if (hiddenWallIds != null && w.id != null && hiddenWallIds!.contains(w.id)) continue;
        final p1 = toCanvas(w.x1, w.y1);
        final p2 = toCanvas(w.x2, w.y2);
        canvas.drawLine(p1, p2, wallPaint);
      }
    }

    // ── Draw path lines ──
    if (showPath && points.length > 1) {
      final pathPaint = Paint()
        ..color = const Color(0xFF1A1A2E).withValues(alpha: 0.35)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;

      for (var i = 1; i < points.length; i++) {
        final p1 = toCanvas(points[i - 1].x, points[i - 1].y);
        final p2 = toCanvas(points[i].x, points[i].y);
        canvas.drawLine(p1, p2, pathPaint);
      }
    }

    // ── Draw measurement dots ──
    if (showDots) {
      final dotBorder = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;

      for (final p in points) {
        final c = toCanvas(p.x, p.y);
        canvas.drawCircle(c, 4, Paint()..color = _rssiColor(p.rssi));
        canvas.drawCircle(c, 4, dotBorder);
      }
    }

    // ── Start marker ──
    if (points.isNotEmpty) {
      final start = toCanvas(points.first.x, points.first.y);
      canvas.drawCircle(start, 7, Paint()..color = Colors.white);
      canvas.drawCircle(
        start,
        7,
        Paint()
          ..color = const Color(0xFF0099FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // ── Room labels ──
    if (labels.isNotEmpty) {
      for (final label in labels) {
        if (draggingLabelId != null && label.id == draggingLabelId) continue;
        final pos = toCanvas(label.x, label.y);
        _drawLabel(canvas, pos, label.name);
      }
    }
  }

  void _drawLabel(Canvas canvas, Offset pos, String text) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1A1A2E),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: pos,
        width: textPainter.width + 12,
        height: textPainter.height + 6,
      ),
      const Radius.circular(4),
    );

    canvas.drawRRect(
      bgRect,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = const Color(0xFF1A1A2E).withValues(alpha: 0.15)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5,
    );

    textPainter.paint(
      canvas,
      Offset(pos.dx - textPainter.width / 2, pos.dy - textPainter.height / 2),
    );
  }

  Color _rssiColor(int rssi) {
    final clamped = rssi.clamp(-90, -30);
    final t = (clamped - (-90)) / (-30 - (-90));

    if (t < 0.5) {
      final tt = t / 0.5;
      return Color.lerp(
        const Color(0xFFFF5252),
        const Color(0xFFFF9100),
        tt,
      )!;
    } else {
      final tt = (t - 0.5) / 0.5;
      return Color.lerp(
        const Color(0xFFFF9100),
        const Color(0xFF00C853),
        tt,
      )!;
    }
  }

  @override
  bool shouldRepaint(HeatmapPainter old) => true;
}

// ── Shared transform helper ──

class CanvasTransform {
  final double scale;
  final double offX;
  final double offY;

  const CanvasTransform({
    required this.scale,
    required this.offX,
    required this.offY,
  });

  Offset toCanvas(double x, double y) =>
      Offset(x * scale + offX, -y * scale + offY);

  /// Compute transform from world bounds to fit within [size].
  /// Uses the same padding/scaling logic as HeatmapPainter.
  static CanvasTransform? compute({
    required List<HeatmapPoint> points,
    IdwGrid? grid,
    required Size size,
  }) {
    if (points.isEmpty && grid == null) return null;

    double minX, maxX, minY, maxY;
    if (grid != null) {
      minX = grid.minX;
      maxX = grid.maxX;
      minY = grid.minY;
      maxY = grid.maxY;
    } else {
      minX = points.first.x;
      maxX = points.first.x;
      minY = points.first.y;
      maxY = points.first.y;
      for (final p in points) {
        minX = math.min(minX, p.x);
        maxX = math.max(maxX, p.x);
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
    }

    const padding = 2.0;
    minX -= padding;
    maxX += padding;
    minY -= padding;
    maxY += padding;

    final rangeX = maxX - minX;
    final rangeY = maxY - minY;
    if (rangeX <= 0 && rangeY <= 0) return null;

    final scaleX = rangeX > 0 ? size.width / rangeX : double.infinity;
    final scaleY = rangeY > 0 ? size.height / rangeY : double.infinity;
    final scale = math.min(scaleX, scaleY);
    final offX = (size.width - rangeX * scale) / 2 - minX * scale;
    final offY = (size.height - rangeY * scale) / 2 + maxY * scale;

    return CanvasTransform(scale: scale, offX: offX, offY: offY);
  }
}

// ── Wall edit overlay painter ──

/// Lightweight overlay for transient edit visuals (walls + labels).
///
/// Paints on top of HeatmapPainter: drag preview, snap guides, selection
/// highlights, and endpoint snap indicators. Uses [ValueNotifier] as repaint
/// listenable for 60fps drag updates without repainting the heavy heatmap.
class WallEditOverlayPainter extends CustomPainter {
  final List<WallSegment> walls;
  final List<RoomLabel> labels;
  final List<HeatmapPoint> points;
  final IdwGrid? grid;

  // ── Wall state ──
  final Offset? dragStart;
  final Offset? dragCurrent;
  final bool isDragging;
  final int? selectedWallId;
  final Offset? snappedEndpoint;

  // ── Wall moving state ──
  final List<WallSegment> movedWalls;
  final bool isMovingWall;

  // ── Label state ──
  final int? selectedLabelId;
  final Offset? labelDragPos;
  final bool isLabelDragging;
  final String? draggingLabelName;

  WallEditOverlayPainter({
    required this.walls,
    this.labels = const [],
    required this.points,
    this.grid,
    this.dragStart,
    this.dragCurrent,
    this.isDragging = false,
    this.selectedWallId,
    this.snappedEndpoint,
    this.movedWalls = const [],
    this.isMovingWall = false,
    this.selectedLabelId,
    this.labelDragPos,
    this.isLabelDragging = false,
    this.draggingLabelName,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final transform = CanvasTransform.compute(
      points: points,
      grid: grid,
      size: size,
    );
    if (transform == null) return;

    // 1. Selected wall highlight (red)
    if (selectedWallId != null) {
      final wall = walls.where((w) => w.id == selectedWallId).firstOrNull;
      if (wall != null) {
        final p1 = transform.toCanvas(wall.x1, wall.y1);
        final p2 = transform.toCanvas(wall.x2, wall.y2);
        canvas.drawLine(
          p1,
          p2,
          Paint()
            ..color = const Color(0xFFFF5252)
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // 2. Drag preview
    if (dragStart != null && dragCurrent != null && isDragging) {
      final startC = transform.toCanvas(dragStart!.dx, dragStart!.dy);
      final endC = transform.toCanvas(dragCurrent!.dx, dragCurrent!.dy);

      // Snap guide lines (faint H/V through start point)
      final guidePaint = Paint()
        ..color = const Color(0xFF0099FF).withValues(alpha: 0.15)
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(0, startC.dy),
        Offset(size.width, startC.dy),
        guidePaint,
      );
      canvas.drawLine(
        Offset(startC.dx, 0),
        Offset(startC.dx, size.height),
        guidePaint,
      );

      // Preview wall line
      canvas.drawLine(
        startC,
        endC,
        Paint()
          ..color = const Color(0xFF0099FF).withValues(alpha: 0.6)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );

      // Start dot (blue filled + white border)
      canvas.drawCircle(
          startC, 6, Paint()..color = const Color(0xFF0099FF));
      canvas.drawCircle(
        startC,
        6,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );

      // End dot (blue outline)
      canvas.drawCircle(
        endC,
        5,
        Paint()
          ..color = const Color(0xFF0099FF).withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    } else if (dragStart != null && !isDragging) {
      // Touch down but not yet dragging — show faint start dot
      final startC = transform.toCanvas(dragStart!.dx, dragStart!.dy);
      canvas.drawCircle(
        startC,
        6,
        Paint()..color = const Color(0xFF0099FF).withValues(alpha: 0.5),
      );
    }

    // 3. Endpoint snap indicator (green circle)
    if (snappedEndpoint != null && isDragging) {
      final snapC =
          transform.toCanvas(snappedEndpoint!.dx, snappedEndpoint!.dy);
      canvas.drawCircle(
        snapC,
        8,
        Paint()..color = const Color(0xFF00C853).withValues(alpha: 0.3),
      );
      canvas.drawCircle(
        snapC,
        8,
        Paint()
          ..color = const Color(0xFF00C853)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // 4. Selected label highlight (blue ring)
    if (selectedLabelId != null) {
      final label =
          labels.where((l) => l.id == selectedLabelId).firstOrNull;
      if (label != null) {
        final pos = transform.toCanvas(label.x, label.y);
        canvas.drawCircle(
          pos,
          14,
          Paint()
            ..color = const Color(0xFF0099FF).withValues(alpha: 0.15),
        );
        canvas.drawCircle(
          pos,
          14,
          Paint()
            ..color = const Color(0xFF0099FF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    // 5. Label drag: full label at new position
    if (isLabelDragging && labelDragPos != null && draggingLabelName != null) {
      final dragC =
          transform.toCanvas(labelDragPos!.dx, labelDragPos!.dy);
      _drawDragLabel(canvas, dragC, draggingLabelName!);
    }

    // 6. Moved walls preview (during wall move drag)
    if (isMovingWall && movedWalls.isNotEmpty) {
      final movedPaint = Paint()
        ..color = const Color(0xFF0099FF).withValues(alpha: 0.6)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final endpointPaint = Paint()
        ..color = const Color(0xFF0099FF).withValues(alpha: 0.4);

      for (final w in movedWalls) {
        final p1 = transform.toCanvas(w.x1, w.y1);
        final p2 = transform.toCanvas(w.x2, w.y2);
        canvas.drawLine(p1, p2, movedPaint);
        canvas.drawCircle(p1, 5, endpointPaint);
        canvas.drawCircle(p2, 5, endpointPaint);
      }
    }
  }

  void _drawDragLabel(Canvas canvas, Offset pos, String text) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1A1A2E),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: pos,
        width: textPainter.width + 12,
        height: textPainter.height + 6,
      ),
      const Radius.circular(4),
    );

    canvas.drawRRect(
      bgRect,
      Paint()..color = const Color(0xFFE3F2FD).withValues(alpha: 0.9),
    );
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = const Color(0xFF0099FF).withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    textPainter.paint(
      canvas,
      Offset(pos.dx - textPainter.width / 2, pos.dy - textPainter.height / 2),
    );
  }

  @override
  bool shouldRepaint(WallEditOverlayPainter old) => true;
}
