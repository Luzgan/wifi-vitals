import 'dart:math' as math;
import 'package:flutter/foundation.dart';

/// Complementary filter fusing gyroscope and compass for heading estimation.
///
/// The gyroscope provides accurate short-term angular changes but drifts
/// over time. The compass provides an absolute heading reference but is
/// noisy in the short term (magnetometer jitter, local interference).
///
/// The complementary filter blends both:
///   heading = alpha × (heading + gyro_delta) + (1-alpha) × compass
///
/// With alpha close to 1 (default 0.97), the gyro dominates short-term
/// updates while compass gradually corrects long-term drift.
class HeadingFilter {
  /// Blend factor: how much to trust gyro (0.97) vs compass (0.03) per update.
  final double alpha;

  static const _significantTurnDeg = 15.0;

  double _headingRad = 0;
  int _lastGyroTimestampUs = 0;
  bool _initialized = false;
  double _prevHeadingDeg = 0;

  HeadingFilter({this.alpha = 0.97});

  /// Current fused heading in radians [0, 2π).
  double get headingRad => _headingRad;

  /// Current fused heading in degrees [0, 360).
  double get headingDeg => _headingRad * 180 / math.pi;

  /// Whether the filter has received its first compass reading.
  bool get isInitialized => _initialized;

  /// Feed a new compass reading.
  ///
  /// On the first call, initializes the heading directly. On subsequent
  /// calls, applies a low-pass correction toward the compass heading.
  void updateCompass(double headingRad) {
    if (!_initialized) {
      _headingRad = headingRad;
      _normalizeHeading();
      _initialized = true;
      _prevHeadingDeg = headingDeg;
      debugPrint('[HEATMAP:HEAD] Initialized: ${headingDeg.toStringAsFixed(0)}deg');
      return;
    }

    // Compass contribution: small correction toward true heading.
    // Uses circular difference to handle 0/2π wraparound.
    final diff = _circularDiff(headingRad, _headingRad);
    _headingRad += (1 - alpha) * diff;
    _normalizeHeading();

    final currentDeg = headingDeg;
    var turnDelta = currentDeg - _prevHeadingDeg;
    if (turnDelta > 180) turnDelta -= 360;
    if (turnDelta < -180) turnDelta += 360;
    if (turnDelta.abs() >= _significantTurnDeg) {
      debugPrint(
          '[HEATMAP:HEAD] Turn: ${_prevHeadingDeg.toStringAsFixed(0)}deg -> '
          '${currentDeg.toStringAsFixed(0)}deg (compass)');
      _prevHeadingDeg = currentDeg;
    }
  }

  /// Feed a new gyroscope event.
  ///
  /// [yawRadPerSec] is the rotation rate around the vertical axis in rad/s.
  /// [timestampUs] is the event timestamp in microseconds.
  void updateGyro(double yawRadPerSec, int timestampUs) {
    if (!_initialized) return;

    if (_lastGyroTimestampUs > 0) {
      final dtSec = (timestampUs - _lastGyroTimestampUs) / 1e6;
      // Sanity: skip if gap > 500ms (e.g. after pause/resume)
      if (dtSec > 0 && dtSec < 0.5) {
        // Gyro integration: heading += angular_velocity × dt
        _headingRad += yawRadPerSec * dtSec;
        _normalizeHeading();

        final currentDeg = headingDeg;
        var turnDelta = currentDeg - _prevHeadingDeg;
        if (turnDelta > 180) turnDelta -= 360;
        if (turnDelta < -180) turnDelta += 360;
        if (turnDelta.abs() >= _significantTurnDeg) {
          debugPrint(
              '[HEATMAP:HEAD] Turn: ${_prevHeadingDeg.toStringAsFixed(0)}deg -> '
              '${currentDeg.toStringAsFixed(0)}deg (gyro)');
          _prevHeadingDeg = currentDeg;
        }
      }
    }
    _lastGyroTimestampUs = timestampUs;
  }

  /// Signed shortest-arc difference from [b] to [a], in radians.
  /// Result is in (-π, π].
  double _circularDiff(double a, double b) {
    var diff = a - b;
    while (diff > math.pi) {
      diff -= 2 * math.pi;
    }
    while (diff < -math.pi) {
      diff += 2 * math.pi;
    }
    return diff;
  }

  void _normalizeHeading() {
    while (_headingRad < 0) {
      _headingRad += 2 * math.pi;
    }
    while (_headingRad >= 2 * math.pi) {
      _headingRad -= 2 * math.pi;
    }
  }

  /// Reset all state. Call when starting a new recording session.
  void reset() {
    _headingRad = 0;
    _lastGyroTimestampUs = 0;
    _initialized = false;
    _prevHeadingDeg = 0;
  }
}
