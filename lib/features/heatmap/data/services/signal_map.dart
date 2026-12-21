import 'dart:math' as math;
import 'dart:typed_data';

import '../models/heatmap_point.dart';
import 'floor_plan.dart';

/// Spreads the readings of one floor over the area around them.
///
/// The area is split into squares of 0.25 m. For every square:
///
///   distance = way to a reading + 2 m for every wall in between
///   weight   = (1 / distance - 1 / 5 m) ^ 2
///   signal   = average of the readings, by weight
///   opacity  = full up to 1.5 m from the closest reading, then fading,
///              nothing from 5 m
///
/// So the color shows the estimated signal, and the opacity shows how much is
/// known about the place.
class SignalSpread {
  /// Side of a square in meters.
  static const square = 0.25;

  /// A reading says nothing about places further away than this, in meters.
  static const reach = 5.0;

  /// Up to this distance a reading counts as fully known, in meters.
  static const sure = 1.5;

  /// A wall makes a reading say as little as this many meters more.
  static const metersPerWall = 2.0;

  /// Closer than this, all readings count the same, in meters.
  static const _nearest = 0.5;

  /// Larger areas get larger squares instead of more of them.
  static const _maxSquaresPerSide = 400;

  const SignalSpread._();

  static SignalMap compute(
    List<HeatmapPoint> points, {
    List<Wall> walls = const [],
  }) {
    if (points.isEmpty) return SignalMap.empty;

    // Whole half meters, so that the squares line up with the rooms.
    double low(Iterable<double> v) =>
        ((v.reduce(math.min) - reach) * 2).floor() / 2;
    double high(Iterable<double> v) =>
        ((v.reduce(math.max) + reach) * 2).ceil() / 2;
    final left = low(points.map((p) => p.x));
    final right = high(points.map((p) => p.x));
    final bottom = low(points.map((p) => p.y));
    final top = high(points.map((p) => p.y));

    final size = [
      square,
      (right - left) / _maxSquaresPerSide,
      (top - bottom) / _maxSquaresPerSide,
    ].reduce(math.max);
    final columns = ((right - left) / size).ceil();
    final rows = ((top - bottom) / size).ceil();

    final weights = Float64List(columns * rows);
    final signal = Float64List(columns * rows);
    final closest = Float64List(columns * rows)
      ..fillRange(0, columns * rows, double.infinity);

    int column(double x) => ((x - left) / size).floor().clamp(0, columns - 1);
    int row(double y) => ((y - bottom) / size).floor().clamp(0, rows - 1);

    for (final p in points) {
      for (var r = row(p.y - reach); r <= row(p.y + reach); r++) {
        final y = bottom + (r + 0.5) * size;
        for (var c = column(p.x - reach); c <= column(p.x + reach); c++) {
          final x = left + (c + 0.5) * size;
          final dx = x - p.x;
          final dy = y - p.y;
          var distance = math.sqrt(dx * dx + dy * dy);
          if (distance >= reach) continue;
          distance += metersPerWall * wallsBetween(x, y, p.x, p.y, walls);
          if (distance >= reach) continue;

          final i = r * columns + c;
          closest[i] = math.min(closest[i], distance);
          final weight = _weight(distance);
          weights[i] += weight;
          signal[i] += weight * p.rssi;
        }
      }
    }

    for (var i = 0; i < signal.length; i++) {
      signal[i] = weights[i] > 0 ? signal[i] / weights[i] : double.nan;
    }
    return SignalMap(
      left: left,
      bottom: bottom,
      size: size,
      columns: columns,
      rows: rows,
      signal: signal,
      opacity: Float64List.fromList([for (final d in closest) opacityAt(d)]),
    );
  }

  static double _weight(double distance) {
    final closeness = 1 / math.max(distance, _nearest) - 1 / reach;
    return closeness * closeness;
  }

  /// Opacity from 0 to 1 at [distance] meters from the closest reading.
  static double opacityAt(double distance) =>
      ((reach - distance) / (reach - sure)).clamp(0.0, 1.0);
}

/// The estimated signal and its opacity for every square, row by row from the
/// bottom.
class SignalMap {
  final double left;
  final double bottom;

  /// Side of one square in meters.
  final double size;
  final int columns;
  final int rows;

  /// Signal in dBm, NaN where nothing is known.
  final Float64List signal;

  /// From 0 (nothing known) to 1.
  final Float64List opacity;

  const SignalMap({
    required this.left,
    required this.bottom,
    required this.size,
    required this.columns,
    required this.rows,
    required this.signal,
    required this.opacity,
  });

  static final empty = SignalMap(
    left: 0,
    bottom: 0,
    size: SignalSpread.square,
    columns: 0,
    rows: 0,
    signal: Float64List(0),
    opacity: Float64List(0),
  );

  bool get isEmpty => columns == 0;
  double get right => left + columns * size;
  double get top => bottom + rows * size;

  int? _indexAt(double x, double y) =>
      x >= left && x < right && y >= bottom && y < top
          ? ((y - bottom) / size).floor() * columns +
              ((x - left) / size).floor()
          : null;

  /// Estimated signal at a place, or null when nothing is known there.
  double? signalAt(double x, double y) {
    final index = _indexAt(x, y);
    if (index == null || signal[index].isNaN) return null;
    return signal[index];
  }

  double opacityAt(double x, double y) {
    final index = _indexAt(x, y);
    return index == null ? 0 : opacity[index];
  }
}
