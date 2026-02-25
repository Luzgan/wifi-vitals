import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/drift_estimator.dart';

void main() {
  late DriftEstimator estimator;

  setUp(() {
    estimator = DriftEstimator();
  });

  group('DriftEstimator confidence radius', () {
    test('initial confidence radius is baseError (0.5m)', () {
      expect(estimator.confidenceRadius, 0.5);
    });

    test('confidence grows with distance walked', () {
      // Walk 50 meters: 0.5 + 0.02 * 50 = 1.5m
      for (int i = 0; i < 71; i++) {
        estimator.addStep(0.7); // 71 steps × 0.7m ≈ 49.7m
      }
      expect(estimator.confidenceRadius, closeTo(1.5, 0.1));
    });

    test('confidence grows linearly', () {
      estimator.addStep(10.0);
      final r1 = estimator.confidenceRadius; // 0.5 + 0.02*10 = 0.7
      estimator.addStep(10.0);
      final r2 = estimator.confidenceRadius; // 0.5 + 0.02*20 = 0.9
      expect(r2 - r1, closeTo(0.2, 0.001));
    });
  });

  group('DriftEstimator position recording', () {
    test('positions are sampled every 5 steps', () {
      // Steps 1-4 should not be recorded, step 5 should
      for (int i = 1; i <= 10; i++) {
        estimator.addStep(0.7);
        estimator.recordPosition(i, i.toDouble(), 0);
      }

      // Only steps 5, 10 should be recorded
      // We can't inspect _visited directly, but we can test via checkRevisit:
      // A revisit check at step 30 near (5.0, 0) should find it
      // (since step 5 was recorded and 30-5=25 >= minStepGap=20)
      final correction = estimator.checkRevisit(30, 5.5, 0);
      expect(correction, isNotNull); // 5.5 is within 2.0m of recorded (5.0, 0)
    });
  });

  group('DriftEstimator revisit detection', () {
    test('revisit detected when near a previous position after minStepGap', () {
      // Record position at step 5
      estimator.recordPosition(5, 0, 0);

      // Walk away for 25 steps
      for (int i = 6; i <= 25; i++) {
        estimator.addStep(0.7);
        estimator.recordPosition(i, i.toDouble(), 0);
      }

      // Return near (0, 0) at step 30
      estimator.addStep(0.7);
      final correction = estimator.checkRevisit(30, 0.5, 0.3);
      expect(correction, isNotNull);

      // Correction should pull toward (0, 0)
      expect(correction!.dx, lessThan(0)); // pull left (toward 0 from 0.5)
      expect(correction.dy, lessThan(0)); // pull down (toward 0 from 0.3)
    });

    test('no revisit within minStepGap', () {
      estimator.recordPosition(5, 0, 0);

      // Check at step 20 (gap = 15 < minStepGap=20)
      final correction = estimator.checkRevisit(20, 0.1, 0.1);
      expect(correction, isNull);
    });

    test('no revisit when far from all recorded positions', () {
      estimator.recordPosition(5, 0, 0);
      estimator.recordPosition(10, 5, 0);

      // Check at step 30 far from both
      final correction = estimator.checkRevisit(30, 100, 100);
      expect(correction, isNull);
    });

    test('revisit correction is 50% of error', () {
      estimator.recordPosition(5, 0, 0);

      // Walk 25+ steps away
      for (int i = 6; i <= 30; i++) {
        estimator.addStep(0.7);
      }

      // Return near (0, 0) but offset by (1.0, 0)
      final correction = estimator.checkRevisit(30, 1.0, 0);
      expect(correction, isNotNull);
      // correction = -(1.0, 0) * 0.5 = (-0.5, 0)
      expect(correction!.dx, closeTo(-0.5, 0.001));
      expect(correction.dy, closeTo(0, 0.001));
    });

    test('confidence radius shrinks after revisit correction', () {
      for (int i = 0; i < 50; i++) {
        estimator.addStep(0.7);
      }
      estimator.recordPosition(5, 0, 0);

      final radiusBefore = estimator.confidenceRadius;
      estimator.checkRevisit(50, 0.5, 0); // trigger revisit
      final radiusAfter = estimator.confidenceRadius;

      expect(radiusAfter, lessThan(radiusBefore));
    });

    test('no revisit for very small distance (< 0.1m)', () {
      estimator.recordPosition(5, 0, 0);

      // Exactly at recorded position
      final correction = estimator.checkRevisit(30, 0.05, 0.05);
      // dist = sqrt(0.0025 + 0.0025) = 0.07 < 0.1 — too close, ignored
      expect(correction, isNull);
    });
  });

  group('DriftEstimator reset', () {
    test('reset clears all state', () {
      estimator.addStep(10);
      estimator.recordPosition(5, 0, 0);
      estimator.reset();

      expect(estimator.confidenceRadius, 0.5); // back to base
      // No revisit possible after reset
      final correction = estimator.checkRevisit(30, 0, 0);
      expect(correction, isNull);
    });
  });
}
