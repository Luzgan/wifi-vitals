import 'package:flutter/foundation.dart';

/// Validates individual steps against physiological walking constraints.
///
/// Rejects steps that are physically impossible (too fast, too long) to
/// reduce position error from false accelerometer detections.
class StepValidator {
  /// Maximum single step displacement in meters.
  /// Even a very tall person (2m × 0.415 = 0.83m) rarely exceeds 1.0m per step.
  final double maxStepLength;

  /// Minimum time between consecutive steps in milliseconds.
  /// Walking cadence rarely exceeds 150 steps/min = 400ms/step.
  /// 250ms allows brisk running cadence.
  final int minStepIntervalMs;

  /// Maximum average walking speed in meters per second.
  /// Normal walking: 1.2–1.5 m/s. 2.0 allows brisk walking / light jogging.
  final double maxSpeed;

  /// Number of recent steps to consider for rolling speed calculation.
  final int speedWindowSize;

  final List<int> _recentStepTimestamps = [];
  int _rejectedCount = 0;

  StepValidator({
    this.maxStepLength = 1.0,
    this.minStepIntervalMs = 250,
    this.maxSpeed = 2.0,
    this.speedWindowSize = 5,
  });

  /// Number of steps rejected since last [reset].
  int get rejectedCount => _rejectedCount;

  /// Validates a proposed step.
  ///
  /// Returns the (possibly clamped) step length to use, or `null` if the
  /// step should be rejected entirely.
  double? validateStep(double proposedStepLength, int timestampMs) {
    // 1. Absolute step length clamp
    final original = proposedStepLength;
    if (proposedStepLength > maxStepLength) {
      proposedStepLength = maxStepLength;
      debugPrint(
          '[HEATMAP:STEP] Clamped: ${original.toStringAsFixed(2)}m -> '
          '${proposedStepLength.toStringAsFixed(2)}m');
    }

    // 2. Minimum interval check — reject rapid-fire false detections
    if (_recentStepTimestamps.isNotEmpty) {
      final elapsed = timestampMs - _recentStepTimestamps.last;
      if (elapsed < minStepIntervalMs) {
        _rejectedCount++;
        debugPrint(
            '[HEATMAP:STEP] Rejected (interval): '
            'elapsed=${elapsed}ms < min=${minStepIntervalMs}ms');
        return null;
      }
    }

    // 3. Rolling speed check — reject if average speed over window is too high
    _recentStepTimestamps.add(timestampMs);
    if (_recentStepTimestamps.length > speedWindowSize) {
      _recentStepTimestamps.removeAt(0);
    }

    if (_recentStepTimestamps.length >= 2) {
      final windowMs =
          _recentStepTimestamps.last - _recentStepTimestamps.first;
      if (windowMs > 0) {
        final stepsInWindow = _recentStepTimestamps.length - 1;
        final distanceInWindow = stepsInWindow * proposedStepLength;
        final speedMps = distanceInWindow / windowMs * 1000;
        if (speedMps > maxSpeed) {
          _rejectedCount++;
          _recentStepTimestamps.removeLast();
          debugPrint(
              '[HEATMAP:STEP] Rejected (speed): '
              'speed=${speedMps.toStringAsFixed(2)} m/s > '
              'max=${maxSpeed.toStringAsFixed(1)} m/s '
              'window=$stepsInWindow steps over ${windowMs}ms');
          return null;
        }
      }
    }

    debugPrint(
        '[HEATMAP:STEP] Accepted: '
        'len=${proposedStepLength.toStringAsFixed(2)}m '
        'windowSteps=${_recentStepTimestamps.length}');
    return proposedStepLength;
  }

  /// Reset all state. Call when starting a new recording session.
  void reset() {
    _recentStepTimestamps.clear();
    _rejectedCount = 0;
  }
}
