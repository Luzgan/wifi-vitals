import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';

/// Estimates position drift in real-time and provides corrections when the
/// user revisits a previously walked location.
///
/// Dead reckoning error grows roughly proportional to distance traveled.
/// This class:
/// 1. Tracks a growing "confidence radius" that shows the user how much
///    they can trust the current position estimate.
/// 2. Detects when the user passes near a previously recorded position
///    (a "revisit") and applies a partial correction to reduce accumulated
///    drift.
class DriftEstimator {
  /// How close (meters) the current position must be to a recorded position
  /// to count as a revisit.
  static const revisitThresholdMeters = 2.0;

  /// Fraction of detected error to correct on revisit (0.5 = 50%).
  /// Applying less than 100% avoids over-correction from noise.
  static const correctionFraction = 0.5;

  /// Minimum steps between current position and a visited position before
  /// it can trigger a revisit. Prevents adjacent points from matching.
  static const minStepGap = 20;

  /// Base uncertainty in meters (initial radius before any walking).
  static const _baseError = 0.5;

  /// Error growth rate: meters of uncertainty per meter walked.
  /// 2% is conservative for filtered pedestrian dead reckoning.
  static const _errorPerMeter = 0.02;

  static const _milestones = [2.0, 5.0, 10.0, 20.0];

  /// Steps to skip revisit checks after a correction, so the user can
  /// walk through a previously visited crossing without getting stuck.
  static const _postCorrectionCooldown = 15;

  final List<_VisitedPoint> _visited = [];
  double _totalDistance = 0;
  double _lastMilestone = 0;
  int _cooldownUntilStep = 0;

  /// Current confidence radius in meters.
  /// Position is estimated to be within this radius of the true position.
  double get confidenceRadius => _baseError + _errorPerMeter * _totalDistance;

  /// Record that a step of [stepLength] meters was taken.
  void addStep(double stepLength) {
    _totalDistance += stepLength;

    final radius = confidenceRadius;
    for (final m in _milestones) {
      if (radius >= m && _lastMilestone < m) {
        debugPrint(
            '[HEATMAP:DRIFT] Confidence reached ${m.toStringAsFixed(0)}m '
            'totalDist=${_totalDistance.toStringAsFixed(0)}m');
        _lastMilestone = m;
        break;
      }
    }
  }

  /// Record a position at a given step index for future revisit detection.
  ///
  /// Call this after each step with the current (x, y) and step count.
  /// Positions are sampled every [_sampleInterval] steps to keep memory
  /// bounded for long surveys.
  void recordPosition(int stepIndex, double x, double y) {
    // Sample every 5 steps to keep list manageable (a 30-min survey at
    // ~100 steps/min = ~600 entries, well within bounds).
    if (stepIndex % 5 != 0) return;
    _visited.add(_VisitedPoint(stepIndex: stepIndex, x: x, y: y));
  }

  /// Check if the current position is near a previously visited position.
  ///
  /// Returns a correction offset if a revisit is detected, `null` otherwise.
  /// The correction should be added to the current (x, y) position.
  ///
  /// Each visited point is consumed after triggering a correction (removed
  /// from future checks) and a cooldown of [_postCorrectionCooldown] steps
  /// is applied. This prevents the user from getting stuck at path crossings
  /// where the same visited point would fire repeatedly.
  Offset? checkRevisit(int currentStepIndex, double currentX, double currentY) {
    // Skip checks during cooldown after a recent correction
    if (currentStepIndex < _cooldownUntilStep) return null;

    for (int i = 0; i < _visited.length; i++) {
      final visited = _visited[i];
      // Only compare with positions recorded sufficiently long ago
      if (currentStepIndex - visited.stepIndex < minStepGap) continue;

      final dx = currentX - visited.x;
      final dy = currentY - visited.y;
      final dist = math.sqrt(dx * dx + dy * dy);

      if (dist < revisitThresholdMeters && dist > 0.1) {
        // Revisit detected: apply partial correction toward visited point
        final correctionX = -dx * correctionFraction;
        final correctionY = -dy * correctionFraction;

        // Partially reset distance accumulator (confidence shrinks)
        _totalDistance *= 0.5;
        _lastMilestone = confidenceRadius;

        // Consume this point so it can't fire again, and start cooldown
        _visited.removeAt(i);
        _cooldownUntilStep = currentStepIndex + _postCorrectionCooldown;

        debugPrint(
            '[HEATMAP:DRIFT] Revisit correction applied, '
            'cooldown until step $_cooldownUntilStep');

        return Offset(correctionX, correctionY);
      }

      // Near-miss: within 2× threshold but outside threshold
      if (dist >= revisitThresholdMeters &&
          dist < revisitThresholdMeters * 2) {
        debugPrint(
            '[HEATMAP:DRIFT] Near-miss revisit: '
            'dist=${dist.toStringAsFixed(2)}m '
            'threshold=${revisitThresholdMeters.toStringAsFixed(1)}m');
      }
    }
    return null;
  }

  /// Reset all state. Call when starting a new recording session.
  void reset() {
    _visited.clear();
    _totalDistance = 0;
    _lastMilestone = 0;
    _cooldownUntilStep = 0;
  }
}

class _VisitedPoint {
  final int stepIndex;
  final double x;
  final double y;

  const _VisitedPoint({
    required this.stepIndex,
    required this.x,
    required this.y,
  });
}
