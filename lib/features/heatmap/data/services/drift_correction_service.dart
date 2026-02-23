import 'dart:math' as math;

import '../models/heatmap_point.dart';

/// Drift correction utilities for dead-reckoning heatmap paths.
class DriftCorrectionService {
  /// Maximum distance (meters) from origin to consider the user
  /// "back at start" and offer loop closure.
  static const loopClosureThreshold = 2.5;

  /// Check if the final position is close enough to the origin (0,0)
  /// to offer loop closure.
  static bool isNearStart(double endX, double endY) {
    final dist = math.sqrt(endX * endX + endY * endY);
    return dist <= loopClosureThreshold;
  }

  /// Distance from end position to origin.
  static double distanceToStart(double endX, double endY) {
    return math.sqrt(endX * endX + endY * endY);
  }

  /// Apply linear loop closure correction to a list of points.
  ///
  /// Assumes the user started at (0,0) and should have ended at (0,0).
  /// Distributes the positional error linearly across all points:
  ///   corrected[i] = original[i] - (error * i / N)
  ///
  /// Returns a new list with corrected x,y values. The original list
  /// is not modified.
  static List<HeatmapPoint> applyLoopClosure(List<HeatmapPoint> points) {
    if (points.length < 2) return points;

    // The drift is the final point's position (should be 0,0 if loop closed)
    final last = points.last;
    final errorX = last.x;
    final errorY = last.y;

    final n = points.length;

    return List.generate(n, (i) {
      final p = points[i];
      // Linear interpolation: point 0 gets 0 correction, point N-1 gets full
      final fraction = i / (n - 1);
      return HeatmapPoint(
        id: p.id,
        sessionId: p.sessionId,
        x: p.x - errorX * fraction,
        y: p.y - errorY * fraction,
        floor: p.floor,
        rssi: p.rssi,
        ssid: p.ssid,
        bssid: p.bssid,
        frequency: p.frequency,
        latency: p.latency,
        packetLoss: p.packetLoss,
        jitter: p.jitter,
        timestamp: p.timestamp,
      );
    });
  }
}
