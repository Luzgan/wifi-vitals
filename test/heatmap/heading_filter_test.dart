import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/heading_filter.dart';

void main() {
  late HeadingFilter filter;

  setUp(() {
    filter = HeadingFilter();
  });

  group('HeadingFilter initialization', () {
    test('starts uninitialized', () {
      expect(filter.hasCompassReference, false);
      expect(filter.headingRad, 0);
    });

    test('first compass reading initializes heading directly', () {
      final north = 0.0;
      filter.updateCompass(north);
      expect(filter.hasCompassReference, true);
      expect(filter.headingRad, closeTo(north, 0.001));
    });

    test('first compass reading sets heading to east', () {
      final east = math.pi / 2;
      filter.updateCompass(east);
      expect(filter.headingRad, closeTo(east, 0.001));
    });

    test('the gyroscope alone follows turns from the starting direction', () {
      for (var i = 0; i <= 50; i++) {
        filter.updateGyro(math.pi / 2, 1000000 + i * 20000); // 90 deg in 1 s
      }
      expect(filter.hasCompassReference, false);
      expect(filter.headingDeg, closeTo(90, 0.1));
    });
  });

  group('HeadingFilter compass that comes in late', () {
    test('before the first step it sets the direction', () {
      filter.updateGyro(1, 1000000);
      filter.updateGyro(1, 1100000);
      filter.updateCompass(math.pi);
      expect(filter.headingDeg, closeTo(180, 0.1));
    });

    test('after a step it must not turn the map', () {
      filter.markStep();
      filter.updateCompass(math.pi);
      expect(filter.headingDeg, closeTo(0, 0.1));

      // From then on it holds that direction and follows later turns.
      for (var i = 0; i < 300; i++) {
        filter.updateCompass(math.pi + math.pi / 2);
      }
      expect(filter.headingDeg, closeTo(90, 1));
    });

    test('after a gap in the sensors the next reading is used as it is', () {
      filter.updateCompass(0);
      filter.updateGyro(0, 1000000);
      filter.updateGyro(0, 9000000); // the app was hidden for 8 seconds
      filter.updateCompass(math.pi / 2);
      expect(filter.headingDeg, closeTo(90, 0.1));
      filter.updateCompass(0);
      expect(filter.headingDeg, closeTo(87.3, 0.1)); // 3% of the way back
    });
  });

  group('HeadingFilter compass-only', () {
    test('compass updates smoothly converge toward new heading', () {
      filter.updateCompass(0); // initialize north

      // Send many compass updates pointing east
      final east = math.pi / 2;
      for (int i = 0; i < 200; i++) {
        filter.updateCompass(east);
      }

      // Should converge close to east
      expect(filter.headingDeg, closeTo(90, 2));
    });

    test('compass wraparound 350° → 10° smooths correctly', () {
      final deg350 = 350 * math.pi / 180;
      final deg10 = 10 * math.pi / 180;

      filter.updateCompass(deg350); // initialize

      // Many updates pointing to 10°
      for (int i = 0; i < 200; i++) {
        filter.updateCompass(deg10);
      }

      // Should converge near 10°, not jump to ~180°
      expect(filter.headingDeg, closeTo(10, 3));
    });

    test('compass wraparound 10° → 350° smooths correctly', () {
      final deg10 = 10 * math.pi / 180;
      final deg350 = 350 * math.pi / 180;

      filter.updateCompass(deg10); // initialize

      for (int i = 0; i < 200; i++) {
        filter.updateCompass(deg350);
      }

      expect(filter.headingDeg, closeTo(350, 3));
    });
  });

  group('HeadingFilter gyro integration', () {
    test('gyro turn is tracked accurately', () {
      filter.updateCompass(0); // initialize north

      // Simulate a 90° turn at 1 rad/s over ~1.57 seconds
      // At 60Hz, that's ~94 samples
      final yawRate = 1.0; // rad/s
      const dtUs = 16667; // ~60Hz in microseconds
      int t = 1000000;

      for (int i = 0; i < 94; i++) {
        t += dtUs;
        filter.updateGyro(yawRate, t);
      }

      // Should be near 90° (gyro integration: 94 * 16.667ms * 1 rad/s ≈ 1.567 rad ≈ 89.8°)
      // Compass pull toward 0° is slight (alpha=0.97)
      expect(filter.headingDeg, closeTo(90, 10));
    });

    test('gyro updates with large gap (>500ms) are skipped', () {
      filter.updateCompass(0); // initialize

      filter.updateGyro(1.0, 1000000); // first gyro sample
      filter.updateGyro(1.0, 2000000); // 1 second later — gap > 500ms

      // The large-gap update should be skipped; heading stays near 0
      expect(filter.headingDeg, closeTo(0, 5));
    });

    test('gyro drift is corrected by compass', () {
      filter.updateCompass(0); // initialize north

      // Apply constant gyro drift: 0.1 rad/s for 5 seconds = 0.5 rad = 28.6°
      // But compass keeps sending north (0)
      const dtUs = 16667;
      int t = 1000000;

      for (int i = 0; i < 300; i++) {
        t += dtUs;
        filter.updateGyro(0.1, t);
        // Compass fires less frequently (every 5 gyro samples ≈ 12Hz)
        if (i % 5 == 0) {
          filter.updateCompass(0);
        }
      }

      // Without compass correction, heading would be ~28.6°
      // With compass pulling back to 0°, heading should be much less
      expect(filter.headingDeg, lessThan(15));
    });
  });

  group('HeadingFilter reset', () {
    test('reset clears all state', () {
      filter.updateCompass(math.pi / 2); // east
      expect(filter.hasCompassReference, true);

      filter.reset();
      expect(filter.hasCompassReference, false);
      expect(filter.headingRad, 0);
    });
  });

  group('HeadingFilter heading always in [0, 360)', () {
    test('heading never negative after gyro integration', () {
      filter.updateCompass(0.1); // just past north

      // Turn left (negative yaw)
      const dtUs = 16667;
      int t = 1000000;
      for (int i = 0; i < 30; i++) {
        t += dtUs;
        filter.updateGyro(-2.0, t);
      }

      expect(filter.headingRad, greaterThanOrEqualTo(0));
      expect(filter.headingRad, lessThan(2 * math.pi));
    });
  });
}
