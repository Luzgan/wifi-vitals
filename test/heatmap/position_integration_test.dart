import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/heading_filter.dart';
import 'package:wifi_measure/features/heatmap/data/services/step_validator.dart';
import 'package:wifi_measure/features/heatmap/data/services/drift_estimator.dart';

/// Simulates a complete position tracking pipeline without real sensors.
///
/// Steps through the same logic as PositionTrackingService but with
/// controlled inputs for heading and step timing.
class PositionSimulator {
  final HeadingFilter headingFilter = HeadingFilter();
  final StepValidator stepValidator = StepValidator();
  final DriftEstimator driftEstimator = DriftEstimator();
  final double stepLength;

  double x = 0;
  double y = 0;
  int stepCount = 0;

  PositionSimulator({this.stepLength = 0.7});

  /// Initialize with a compass heading (radians).
  void initHeading(double headingRad) {
    headingFilter.updateCompass(headingRad);
  }

  /// Set compass heading and optionally gyro heading.
  void setHeading(double compassRad, {double? gyroYawRadPerSec, int? gyroTimestampUs}) {
    headingFilter.updateCompass(compassRad);
    if (gyroYawRadPerSec != null && gyroTimestampUs != null) {
      headingFilter.updateGyro(gyroYawRadPerSec, gyroTimestampUs);
    }
  }

  /// Attempt to register a step at the given timestamp.
  /// Returns true if the step was accepted.
  bool step(int timestampMs) {
    final validated = stepValidator.validateStep(stepLength, timestampMs);
    if (validated == null) return false;

    stepCount++;
    final heading = headingFilter.headingRad;
    x += validated * math.sin(heading);
    y += validated * math.cos(heading);

    driftEstimator.addStep(validated);
    driftEstimator.recordPosition(stepCount, x, y);

    final correction = driftEstimator.checkRevisit(stepCount, x, y);
    if (correction != null) {
      x += correction.dx;
      y += correction.dy;
    }

    return true;
  }

  double get distanceFromOrigin => math.sqrt(x * x + y * y);
  double get confidenceRadius => driftEstimator.confidenceRadius;
}

void main() {
  group('Straight line walk', () {
    test('20 steps north → position near (0, 14m)', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0); // north

      for (int i = 0; i < 20; i++) {
        sim.setHeading(0); // steady compass north
        sim.step(1000 + i * 500);
      }

      // 20 steps × 0.7m = 14.0m north
      expect(sim.x, closeTo(0, 0.5)); // no east drift
      expect(sim.y, closeTo(14.0, 0.5));
      expect(sim.stepCount, 20);
    });

    test('20 steps east → position near (14m, 0)', () {
      final sim = PositionSimulator(stepLength: 0.7);
      final east = math.pi / 2;
      sim.initHeading(east);

      for (int i = 0; i < 20; i++) {
        sim.setHeading(east);
        sim.step(1000 + i * 500);
      }

      expect(sim.x, closeTo(14.0, 0.5));
      expect(sim.y, closeTo(0, 0.5));
    });

    test('straight walk with noisy compass (±5°) stays roughly straight', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0); // north

      final rng = math.Random(42);
      for (int i = 0; i < 30; i++) {
        // Compass jitter ±5°
        final noise = (rng.nextDouble() - 0.5) * 10 * math.pi / 180;
        sim.setHeading(0 + noise);
        sim.step(1000 + i * 500);
      }

      // 30 steps × 0.7m = 21m. With ±5° jitter, lateral drift should be modest
      expect(sim.y, closeTo(21, 2)); // mostly north
      expect(sim.x.abs(), lessThan(3)); // limited east/west drift
    });
  });

  group('L-shaped walk', () {
    test('10 north + 10 east → position near (7m, 7m)', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0); // north

      // Walk north for 10 steps
      for (int i = 0; i < 10; i++) {
        sim.setHeading(0);
        sim.step(1000 + i * 500);
      }

      // Turn east
      final east = math.pi / 2;
      // Feed many compass updates so heading converges
      for (int i = 0; i < 100; i++) {
        sim.setHeading(east);
      }

      // Walk east for 10 steps
      for (int i = 0; i < 10; i++) {
        sim.setHeading(east);
        sim.step(6000 + i * 500);
      }

      expect(sim.x, closeTo(7.0, 1.0));
      expect(sim.y, closeTo(7.0, 1.0));
      expect(sim.stepCount, 20);
    });
  });

  group('Square loop walk', () {
    test('square path (10 each direction) returns near origin', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0);
      int t = 1000;

      final directions = [
        0.0,            // north
        math.pi / 2,   // east
        math.pi,        // south
        3 * math.pi / 2, // west
      ];

      for (final dir in directions) {
        // Turn: many compass updates to converge heading
        for (int i = 0; i < 100; i++) {
          sim.setHeading(dir);
        }
        // Walk 10 steps
        for (int i = 0; i < 10; i++) {
          sim.setHeading(dir);
          sim.step(t);
          t += 500;
        }
      }

      // Should be near origin: 10×0.7=7m each direction, square loop
      expect(sim.x.abs(), lessThan(2.0));
      expect(sim.y.abs(), lessThan(2.0));
      expect(sim.stepCount, 40);
    });
  });

  group('Mixed pace walking', () {
    test('varying step intervals (350-600ms) all accepted', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0);

      final intervals = [500, 450, 400, 550, 600, 350, 500, 380, 520, 470];
      int t = 1000;
      int accepted = 0;

      for (final interval in intervals) {
        t += interval;
        sim.setHeading(0);
        if (sim.step(t)) accepted++;
      }

      expect(accepted, intervals.length);
    });
  });

  group('Drift estimator in integration', () {
    test('confidence radius grows during walk', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0);

      final radiusStart = sim.confidenceRadius;

      for (int i = 0; i < 50; i++) {
        sim.setHeading(0);
        sim.step(1000 + i * 500);
      }

      expect(sim.confidenceRadius, greaterThan(radiusStart));
    });

    test('revisit correction reduces position error on loop', () {
      final sim = PositionSimulator(stepLength: 0.7);
      sim.initHeading(0);
      int t = 1000;

      // Walk north 15 steps
      for (int i = 0; i < 15; i++) {
        sim.setHeading(0);
        sim.step(t);
        t += 500;
      }

      // Turn south and walk back 15 steps
      for (int i = 0; i < 100; i++) {
        sim.setHeading(math.pi);
      }
      for (int i = 0; i < 15; i++) {
        sim.setHeading(math.pi);
        sim.step(t);
        t += 500;
      }

      // After walking out and back, should be close to origin
      // Drift estimator may have applied correction when near recorded positions
      expect(sim.distanceFromOrigin, lessThan(3.0));
    });
  });

  group('Edge cases', () {
    test('zero step length produces no movement', () {
      final sim = PositionSimulator(stepLength: 0.0);
      sim.initHeading(0);

      for (int i = 0; i < 10; i++) {
        sim.setHeading(0);
        sim.step(1000 + i * 500);
      }

      expect(sim.x, 0);
      expect(sim.y, 0);
    });

    test('heading at 45° moves diagonally', () {
      final sim = PositionSimulator(stepLength: 1.0);
      final heading45 = math.pi / 4;
      sim.initHeading(heading45);

      for (int i = 0; i < 100; i++) {
        sim.setHeading(heading45);
      }
      sim.step(1000);

      // At 45°: x = sin(45°) = 0.707, y = cos(45°) = 0.707
      expect(sim.x, closeTo(0.707, 0.1));
      expect(sim.y, closeTo(0.707, 0.1));
    });
  });
}
