import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/heatmap_point.dart';
import '../../data/models/room_label.dart';
import '../../data/models/wall_segment.dart';
import '../../data/services/idw_service.dart';
import 'signal_color.dart';

/// Paints a finished survey: the colored squares, the path, the readings, the
/// walls and the room labels.
///
/// Every view of a survey uses this painter, so walls and labels are always in
/// the same place.
class HeatmapPainter extends CustomPainter {
  final IdwGrid grid;
  final List<HeatmapPoint> points;
  final List<WallSegment> walls;
  final List<RoomLabel> labels;
  final bool showHeatmap;
  final bool showPath;

  /// Color the path by signal instead of drawing it in gray.
  final bool colorPath;
  final bool showDeadZones;
  final double opacity;
  final int? draggingLabelId;
  final Set<int>? hiddenWallIds;

  HeatmapPainter({
    required this.grid,
    required this.points,
    this.walls = const [],
    this.labels = const [],
    this.showHeatmap = true,
    this.showPath = true,
    this.colorPath = false,
    this.showDeadZones = true,
    this.opacity = 0.55,
    this.draggingLabelId,
    this.hiddenWallIds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final transform = CanvasTransform.compute(grid: grid, size: size);
    if (transform == null) return;
    final toCanvas = transform.toCanvas;

    // ── Colored squares ──
    if (showHeatmap) {
      final cellW = (grid.maxX - grid.minX) / grid.cols;
      final cellH = (grid.maxY - grid.minY) / grid.rows;
      // Smoothed edges would leave thin lines between the squares.
      final cellPaint = Paint()..isAntiAlias = false;
      for (var row = 0; row < grid.rows; row++) {
        for (var col = 0; col < grid.cols; col++) {
          if (!grid.hasValueAt(row, col)) continue;
          final x = grid.minX + col * cellW;
          final y = grid.minY + row * cellH;
          cellPaint.color =
              signalColor(grid.valueAt(row, col)).withValues(alpha: opacity);
          canvas.drawRect(
            Rect.fromPoints(toCanvas(x, y + cellH), toCanvas(x + cellW, y)),
            cellPaint,
          );
        }
      }
    }

    // ── Dead zones ──
    if (showDeadZones) {
      final fill = Paint()..color = signalWeak.withValues(alpha: 0.15);
      final border = Paint()
        ..color = signalWeak.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (final p in points.where(isDeadZone)) {
        final c = toCanvas(p.x, p.y);
        canvas.drawCircle(c, 12, fill);
        canvas.drawCircle(c, 12, border);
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

    // ── Path ──
    if (showPath) {
      for (var i = 1; i < points.length; i++) {
        canvas.drawLine(
          toCanvas(points[i - 1].x, points[i - 1].y),
          toCanvas(points[i].x, points[i].y),
          Paint()
            ..color = colorPath
                ? pointColor(points[i])
                : const Color(0xFF1A1A2E).withValues(alpha: 0.35)
            ..strokeWidth = colorPath ? 4 : 2.5
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // ── Readings ──
    for (final p in points) {
      drawReading(canvas, toCanvas(p.x, p.y), p);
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
          fontFamily: appFontFamily,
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

  Offset toWorld(Offset canvas) =>
      Offset((canvas.dx - offX) / scale, -(canvas.dy - offY) / scale);

  /// Free space around the squares, in meters.
  static const _padding = 0.5;

  /// Fit the whole survey into [size]. Null when there is nothing to show.
  static CanvasTransform? compute({required IdwGrid grid, required Size size}) {
    if (grid.isEmpty || size.isEmpty) return null;

    final minX = grid.minX - _padding;
    final maxY = grid.maxY + _padding;
    final rangeX = grid.maxX + _padding - minX;
    final rangeY = maxY - (grid.minY - _padding);
    final scale = math.min(size.width / rangeX, size.height / rangeY);

    return CanvasTransform(
      scale: scale,
      offX: (size.width - rangeX * scale) / 2 - minX * scale,
      offY: (size.height - rangeY * scale) / 2 + maxY * scale,
    );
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
  final IdwGrid grid;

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
    required this.grid,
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
    final transform = CanvasTransform.compute(grid: grid, size: size);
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
          fontFamily: appFontFamily,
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
