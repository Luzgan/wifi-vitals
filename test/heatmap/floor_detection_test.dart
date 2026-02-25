import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/floor_detection_service.dart';

void main() {
  late FloorDetectionService service;
  late List<int> floorChanges;

  setUp(() {
    service = FloorDetectionService();
    floorChanges = [];
    service.floorStream.listen(floorChanges.add);
  });

  tearDown(() {
    service.dispose();
  });

  /// Feed N samples at the given pressure, spaced 500ms apart.
  void feedSamples(double pressure, int count, {required int startMs}) {
    for (var i = 0; i < count; i++) {
      service.processPressureSample(pressure,
          timestampMs: startMs + i * 500);
    }
  }

  /// Flush the async broadcast stream events so floorChanges is up to date.
  Future<void> flushStream() => Future.delayed(Duration.zero);

  group('FloorDetectionService', () {
    group('basic floor detection', () {
      test('baseline established from first smoothed reading', () {
        service.processPressureSample(1013.00, timestampMs: 0);
        expect(service.currentFloor, 0);
      });

      test('going up one floor (pressure decreases ~0.36 hPa)', () async {
        service.processPressureSample(1013.00, timestampMs: 0);

        // Simulate going up: pressure drops 0.36 hPa
        feedSamples(1012.64, 8, startMs: 500);

        expect(service.currentFloor, 1);
        await flushStream();
        expect(floorChanges, contains(1));
      });

      test('going down one floor (pressure increases ~0.36 hPa)', () async {
        service.processPressureSample(1013.00, timestampMs: 0);

        feedSamples(1013.36, 8, startMs: 500);

        expect(service.currentFloor, -1);
        await flushStream();
        expect(floorChanges, contains(-1));
      });

      test('going up two floors', () {
        service.processPressureSample(1013.00, timestampMs: 0);

        feedSamples(1012.28, 10, startMs: 500);

        expect(service.currentFloor, 2);
      });

      test('going down then back up', () {
        service.processPressureSample(1013.00, timestampMs: 0);

        // Go down one floor
        feedSamples(1013.36, 8, startMs: 500);
        expect(service.currentFloor, -1);

        // Return to original floor
        feedSamples(1013.00, 8, startMs: 4500);
        expect(service.currentFloor, 0);
      });
    });

    group('EMA smoothing', () {
      test('single noisy spike does not trigger false floor change', () async {
        service.processPressureSample(1013.00, timestampMs: 0);

        // Several stable readings
        feedSamples(1013.00, 4, startMs: 500);

        // One noisy spike: +0.5 hPa (would be floor -1 without smoothing)
        service.processPressureSample(1013.50, timestampMs: 2500);

        // Back to normal immediately
        feedSamples(1013.00, 6, startMs: 3000);

        expect(service.currentFloor, 0);
        await flushStream();
        expect(floorChanges, isEmpty);
      });

      test('EMA smooths noisy transition (oscillating readings)', () {
        service.processPressureSample(1013.00, timestampMs: 0);

        // Simulate noisy descent: readings oscillate around the target
        final noisyReadings = [
          1013.20, // partial descent
          1013.30, // more descent
          1013.38, // near target
          1013.32, // oscillation back
          1013.40, // past target
          1013.35, // oscillation
          1013.38, // settling
          1013.36, // settling
          1013.37, // settling
          1013.36, // stable at target
          1013.36,
          1013.36,
        ];

        for (var i = 0; i < noisyReadings.length; i++) {
          service.processPressureSample(noisyReadings[i],
              timestampMs: 500 + i * 500);
        }

        expect(service.currentFloor, -1);
      });

      test('baseline captured from smoothed pressure, not raw', () {
        service.processPressureSample(1013.00, timestampMs: 0);

        feedSamples(1013.00, 6, startMs: 500);
        expect(service.currentFloor, 0);
      });
    });

    group('debounce', () {
      test('pressure change held less than 2s does not trigger', () async {
        service.processPressureSample(1013.00, timestampMs: 0);

        // Brief pressure change (3 samples = 1.5s < 2s debounce)
        feedSamples(1012.64, 3, startMs: 500);

        // Change reverts before debounce completes
        feedSamples(1013.00, 6, startMs: 2000);

        expect(service.currentFloor, 0);
        await flushStream();
        expect(floorChanges, isEmpty);
      });

      test('sustained pressure change triggers after 2s', () {
        service.processPressureSample(1013.00, timestampMs: 0);

        feedSamples(1012.64, 10, startMs: 500);

        expect(service.currentFloor, 1);
      });
    });

    group('edge cases', () {
      test('identical pressure readings produce floor 0', () {
        service.processPressureSample(1013.00, timestampMs: 0);
        feedSamples(1013.00, 10, startMs: 500);
        expect(service.currentFloor, 0);
      });

      test('very small pressure change (below half threshold) stays floor 0',
          () {
        service.processPressureSample(1013.00, timestampMs: 0);

        feedSamples(1013.10, 10, startMs: 500);
        expect(service.currentFloor, 0);
      });

      test('quick stair descent with gradually changing pressure detects floor',
          () {
        service.processPressureSample(1013.00, timestampMs: 0);

        final stairReadings = [
          1013.05, 1013.10, 1013.18, 1013.25, 1013.32,
          1013.36, 1013.36, 1013.36, 1013.36, 1013.36,
        ];

        for (var i = 0; i < stairReadings.length; i++) {
          service.processPressureSample(stairReadings[i],
              timestampMs: 500 + i * 500);
        }

        expect(service.currentFloor, -1);
      });
    });
  });
}
