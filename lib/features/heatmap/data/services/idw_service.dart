import 'dart:math' as math;
import 'dart:typed_data';

import '../models/heatmap_point.dart';

/// Inverse Distance Weighting (IDW) interpolation for heatmap generation.
///
/// Produces a low-resolution grid of interpolated RSSI values from sparse
/// measurement points. Each grid cell is the weighted average of nearby
/// measurements, where weight = 1 / distance^[power].
class IdwService {
  /// IDW power parameter. Higher = sharper falloff, more local influence.
  final double power;

  /// Grid resolution: meters per grid cell.
  /// Lower = more detail but slower. 0.5 m is a good balance for indoor.
  final double cellSize;

  const IdwService({this.power = 2.0, this.cellSize = 0.5});

  /// Compute an interpolated RSSI grid from measurement [points].
  ///
  /// Returns an [IdwGrid] containing the 2D Float64 matrix, dimensions,
  /// and the world-space bounds used for mapping grid↔canvas.
  IdwGrid compute(List<HeatmapPoint> points) {
    if (points.isEmpty) return IdwGrid.empty();

    // Determine world-space bounds with padding
    var minX = points.first.x, maxX = points.first.x;
    var minY = points.first.y, maxY = points.first.y;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }

    // Extend bounds by 1 meter so the heatmap bleeds past the outermost points
    const extend = 1.0;
    minX -= extend;
    maxX += extend;
    minY -= extend;
    maxY += extend;

    final rangeX = maxX - minX;
    final rangeY = maxY - minY;

    // Grid dimensions
    final cols = math.max(1, (rangeX / cellSize).ceil());
    final rows = math.max(1, (rangeY / cellSize).ceil());

    // Cap grid size to avoid extreme memory usage (e.g. 400×400 max)
    final maxDim = 400;
    final actualCols = math.min(cols, maxDim);
    final actualRows = math.min(rows, maxDim);
    final actualCellW = rangeX / actualCols;
    final actualCellH = rangeY / actualRows;

    final grid = Float64List(actualRows * actualCols);

    // Pre-extract coordinates for tight loop
    final n = points.length;
    final px = Float64List(n);
    final py = Float64List(n);
    final pr = Float64List(n);
    for (var i = 0; i < n; i++) {
      px[i] = points[i].x;
      py[i] = points[i].y;
      pr[i] = points[i].rssi.toDouble();
    }

    // IDW interpolation
    for (var row = 0; row < actualRows; row++) {
      final worldY = minY + (row + 0.5) * actualCellH;
      for (var col = 0; col < actualCols; col++) {
        final worldX = minX + (col + 0.5) * actualCellW;

        double weightSum = 0;
        double valueSum = 0;
        bool exact = false;

        for (var i = 0; i < n; i++) {
          final dx = worldX - px[i];
          final dy = worldY - py[i];
          final distSq = dx * dx + dy * dy;

          if (distSq < 1e-10) {
            // Exactly on a measurement point
            grid[row * actualCols + col] = pr[i];
            exact = true;
            break;
          }

          // weight = 1 / dist^power. For power=2: 1/distSq.
          // For other powers: 1 / dist^power = 1 / (distSq^(power/2))
          final weight = 1.0 / math.pow(distSq, power / 2);
          weightSum += weight;
          valueSum += weight * pr[i];
        }

        if (!exact) {
          grid[row * actualCols + col] =
              weightSum > 0 ? valueSum / weightSum : -90;
        }
      }
    }

    return IdwGrid(
      data: grid,
      rows: actualRows,
      cols: actualCols,
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
    );
  }
}

/// Result of IDW interpolation — a 2D grid of RSSI values.
class IdwGrid {
  /// Row-major RSSI values. Index = row * cols + col.
  final Float64List data;
  final int rows;
  final int cols;

  /// World-space bounds (meters) that the grid covers.
  final double minX, maxX, minY, maxY;

  const IdwGrid({
    required this.data,
    required this.rows,
    required this.cols,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });

  factory IdwGrid.empty() => IdwGrid(
        data: Float64List(0),
        rows: 0,
        cols: 0,
        minX: 0,
        maxX: 0,
        minY: 0,
        maxY: 0,
      );

  bool get isEmpty => data.isEmpty;

  /// Get interpolated RSSI at grid position.
  double valueAt(int row, int col) => data[row * cols + col];
}
