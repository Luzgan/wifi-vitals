import 'dart:math' as math;

import '../models/heatmap_point.dart';

/// Closes the path when the walk ended where it began.
///
/// This is the only correction of positions in the app. It runs once, after
/// the survey, and only when the user says they are back at the start.
class DriftCorrectionService {
  const DriftCorrectionService._();

  /// The question is asked up to this distance from the start.
  static const minThreshold = 2.5;

  /// On long walks the gap is larger, so the limit grows with the distance.
  static const thresholdPerMeterWalked = 0.05;

  /// A smaller gap than this is not worth a question.
  static const minGap = 0.3;

  static double threshold(double walked) =>
      math.max(minThreshold, thresholdPerMeterWalked * walked);

  static bool isNearStart(double x, double y, {required double walked}) =>
      distanceToStart(x, y) <= threshold(walked);

  /// Whether to ask if the walk ended on the same spot.
  static bool canClose(double x, double y, {required double walked}) =>
      distanceToStart(x, y) >= minGap && isNearStart(x, y, walked: walked);

  static double distanceToStart(double x, double y) => math.sqrt(x * x + y * y);

  /// Shift [points] so that the end of the walk lands on the start (0, 0).
  ///
  /// The gap is spread by distance walked: a point halfway along the walk
  /// moves by half the gap, the start does not move, the end moves by all of
  /// it. [endX] and [endY] are the position when the survey was stopped.
  static List<HeatmapPoint> applyLoopClosure(
    List<HeatmapPoint> points, {
    required double endX,
    required double endY,
  }) {
    final walked = <double>[];
    var total = 0.0;
    var lastX = 0.0;
    var lastY = 0.0;
    for (final p in points) {
      total += distanceToStart(p.x - lastX, p.y - lastY);
      walked.add(total);
      lastX = p.x;
      lastY = p.y;
    }
    total += distanceToStart(endX - lastX, endY - lastY);
    if (total == 0) return points;

    return [
      for (var i = 0; i < points.length; i++)
        points[i].copyWith(
          x: points[i].x - endX * walked[i] / total,
          y: points[i].y - endY * walked[i] / total,
        ),
    ];
  }
}
