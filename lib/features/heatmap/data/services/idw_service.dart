import 'dart:math' as math;
import 'dart:typed_data';

import '../models/heatmap_point.dart';

/// Fills the space between readings with estimated signal values.
///
/// The area is split into squares of [cellSize] meters. Each square gets the
/// weighted average of the readings within [radius] meters of it. A close
/// reading counts much more than a far one, and the weight fades to zero at
/// [radius]:
///
///   weight = (1 / distance - 1 / radius) ^ 2
///
/// A square with no reading within [radius] stays empty. This is an average
/// of nearby readings, not a model of radio waves: it knows nothing about
/// walls.
class IdwService {
  /// Side of one square in meters.
  final double cellSize;

  /// A reading says nothing about places further away than this, in meters.
  final double radius;

  /// Readings closer than this all count the same, in meters.
  static const _minDistance = 0.1;

  /// Larger areas get larger squares instead of more of them.
  static const _maxSquaresPerSide = 400;

  const IdwService({this.cellSize = 0.5, this.radius = 3.0});

  IdwGrid compute(List<HeatmapPoint> points) {
    if (points.isEmpty) return IdwGrid.empty();

    var minX = points.first.x, maxX = points.first.x;
    var minY = points.first.y, maxY = points.first.y;
    for (final p in points) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    minX -= radius;
    maxX += radius;
    minY -= radius;
    maxY += radius;

    final cols = _squares(maxX - minX);
    final rows = _squares(maxY - minY);
    final cellW = (maxX - minX) / cols;
    final cellH = (maxY - minY) / rows;

    final data = Float64List(rows * cols);
    for (var row = 0; row < rows; row++) {
      final y = minY + (row + 0.5) * cellH;
      for (var col = 0; col < cols; col++) {
        final x = minX + (col + 0.5) * cellW;
        data[row * cols + col] = _valueAt(x, y, points);
      }
    }

    return IdwGrid(
      data: data,
      rows: rows,
      cols: cols,
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
    );
  }

  int _squares(double meters) =>
      (meters / cellSize).ceil().clamp(1, _maxSquaresPerSide);

  double _valueAt(double x, double y, List<HeatmapPoint> points) {
    final radiusSq = radius * radius;
    var weights = 0.0;
    var values = 0.0;
    for (final p in points) {
      final dx = x - p.x;
      final dy = y - p.y;
      final distanceSq = dx * dx + dy * dy;
      if (distanceSq >= radiusSq) continue;
      final distance = math.max(math.sqrt(distanceSq), _minDistance);
      final closeness = 1 / distance - 1 / radius;
      final weight = closeness * closeness;
      weights += weight;
      values += weight * p.rssi;
    }
    return weights > 0 ? values / weights : double.nan;
  }
}

/// The estimated signal for every square, row by row from the south.
class IdwGrid {
  /// Signal in dBm, or NaN for a square with no reading nearby.
  final Float64List data;
  final int rows;
  final int cols;

  /// Area covered by the squares, in meters from the start.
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

  double valueAt(int row, int col) => data[row * cols + col];

  /// Whether there was a reading close enough to this square.
  bool hasValueAt(int row, int col) => !valueAt(row, col).isNaN;
}
