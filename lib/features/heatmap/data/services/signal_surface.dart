import 'dart:math' as math;

import '../models/heatmap_point.dart';

/// One smooth surface through all readings of a floor. From one reading to
/// the next the signal changes evenly.
///
///   signal = base + sum(slope of a reading * distance to it)
///
/// The slopes add up to 0 and are chosen so that the surface meets the
/// readings. It gives way a little, so two readings on the same spot are
/// averaged.
class SignalSurface {
  /// How much the surface gives way. With 0 it would meet every reading
  /// exactly and be a cliff between two different ones on the same spot.
  static const _soft = 0.5;

  /// With more readings than this, close ones are averaged first.
  static const _most = 120;

  final List<_Reading> _readings;
  final List<double> _slopes;
  final double _base;
  final double _weakest;
  final double _strongest;

  const SignalSurface._(
    this._readings,
    this._slopes,
    this._base,
    this._weakest,
    this._strongest,
  );

  factory SignalSurface.through(List<HeatmapPoint> points) {
    final readings = _thinnedOut(
        [for (final p in points) (x: p.x, y: p.y, signal: p.rssi.toDouble())]);
    final n = readings.length;
    final solution = _solve([
      for (var i = 0; i < n; i++)
        [
          for (var j = 0; j < n; j++)
            i == j ? -_soft : _distance(readings[i], readings[j]),
          1,
          readings[i].signal,
        ],
      [...List.filled(n, 1.0), 0, 0],
    ]);
    final signals = readings.map((r) => r.signal);
    return SignalSurface._(
      readings,
      solution.sublist(0, n),
      solution[n],
      signals.reduce(math.min),
      signals.reduce(math.max),
    );
  }

  /// The signal at a place, never weaker or stronger than all readings.
  double at(double x, double y) {
    var signal = _base;
    for (var i = 0; i < _readings.length; i++) {
      final dx = x - _readings[i].x;
      final dy = y - _readings[i].y;
      signal += _slopes[i] * math.sqrt(dx * dx + dy * dy);
    }
    return signal.clamp(_weakest, _strongest);
  }

  /// At most [_most] readings: the average of every square with some in it.
  static List<_Reading> _thinnedOut(List<_Reading> all) {
    var readings = all;
    for (var square = 0.5; readings.length > _most; square *= 1.5) {
      final squares = <(int, int), List<_Reading>>{};
      for (final r in all) {
        final key = ((r.x / square).floor(), (r.y / square).floor());
        squares.putIfAbsent(key, () => []).add(r);
      }
      double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
      readings = [
        for (final group in squares.values)
          (
            x: mean(group.map((r) => r.x)),
            y: mean(group.map((r) => r.y)),
            signal: mean(group.map((r) => r.signal)),
          ),
      ];
    }
    return readings;
  }

  static double _distance(_Reading a, _Reading b) =>
      math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

  /// Solves linear equations. Every row ends with its result.
  static List<double> _solve(List<List<double>> rows) {
    final n = rows.length;
    for (var i = 0; i < n; i++) {
      var largest = i;
      for (var k = i + 1; k < n; k++) {
        if (rows[k][i].abs() > rows[largest][i].abs()) largest = k;
      }
      final row = rows[largest];
      rows[largest] = rows[i];
      rows[i] = row;
      for (var k = i + 1; k < n; k++) {
        final factor = rows[k][i] / row[i];
        if (factor == 0) continue;
        for (var j = i; j <= n; j++) {
          rows[k][j] -= factor * row[j];
        }
      }
    }
    final result = List.filled(n, 0.0);
    for (var i = n - 1; i >= 0; i--) {
      var rest = rows[i][n];
      for (var j = i + 1; j < n; j++) {
        rest -= rows[i][j] * result[j];
      }
      result[i] = rest / rows[i][i];
    }
    return result;
  }
}

typedef _Reading = ({double x, double y, double signal});
