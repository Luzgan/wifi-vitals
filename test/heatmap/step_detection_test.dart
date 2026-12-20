import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/position_tracking_service.dart';

/// Generate a synthetic accelerometer magnitude waveform for one step.
///
/// A step produces a sine-like acceleration peak:
/// - baseline: ~0.3 m/s² (phone in hand, gravity-compensated)
/// - peak: ~2.0-3.0 m/s²
/// - duration: ~200-300ms (12-18 samples at 60Hz)
///
/// Returns list of (magnitude, timestampMs) pairs.
List<(double mag, int timeMs)> generateStepWaveform({
  required int startTimeMs,
  double baseline = 0.3,
  double peakMag = 2.5,
  int durationMs = 250,
  int sampleRateHz = 60,
}) {
  final samples = <(double, int)>[];
  final dtMs = (1000 / sampleRateHz).round();
  final numSamples = (durationMs / dtMs).ceil();

  for (int i = 0; i < numSamples; i++) {
    final t = i / numSamples; // 0..1
    // Sine-wave peak shape
    final mag = baseline + (peakMag - baseline) * math.sin(t * math.pi);
    final timeMs = startTimeMs + i * dtMs;
    samples.add((mag, timeMs));
  }

  return samples;
}

/// Generate a flat (stationary) waveform at a given baseline with optional noise.
List<(double mag, int timeMs)> generateStationary({
  required int startTimeMs,
  required int durationMs,
  double baseline = 0.3,
  double noiseAmplitude = 0.1,
  int sampleRateHz = 60,
}) {
  final samples = <(double, int)>[];
  final dtMs = (1000 / sampleRateHz).round();
  final numSamples = (durationMs / dtMs).ceil();
  final rng = math.Random(42); // deterministic

  for (int i = 0; i < numSamples; i++) {
    final noise = (rng.nextDouble() - 0.5) * 2 * noiseAmplitude;
    final mag = baseline + noise;
    final timeMs = startTimeMs + i * dtMs;
    samples.add((mag, timeMs));
  }

  return samples;
}

/// Generate N steps of walking with gaps between them.
List<(double mag, int timeMs)> generateWalking({
  required int startTimeMs,
  required int numSteps,
  double baseline = 0.3,
  double peakMag = 2.5,
  int stepPeriodMs = 500, // time between step peaks
  int stepDurationMs = 250, // duration of single step waveform
  int sampleRateHz = 60,
}) {
  final samples = <(double, int)>[];

  for (int step = 0; step < numSteps; step++) {
    final stepStartMs = startTimeMs + step * stepPeriodMs;

    // Generate step waveform
    final stepSamples = generateStepWaveform(
      startTimeMs: stepStartMs,
      baseline: baseline,
      peakMag: peakMag,
      durationMs: stepDurationMs,
      sampleRateHz: sampleRateHz,
    );
    samples.addAll(stepSamples);

    // Fill gap between steps with baseline
    final stepEndMs = stepStartMs + stepDurationMs;
    final nextStepStartMs = stepStartMs + stepPeriodMs;
    if (nextStepStartMs > stepEndMs) {
      final gapSamples = generateStationary(
        startTimeMs: stepEndMs,
        durationMs: nextStepStartMs - stepEndMs,
        baseline: baseline,
        noiseAmplitude: 0.05,
        sampleRateHz: sampleRateHz,
      );
      samples.addAll(gapSamples);
    }
  }

  return samples;
}

/// Generate hand jitter: rapid oscillations that should NOT trigger steps.
List<(double mag, int timeMs)> generateJitter({
  required int startTimeMs,
  required int durationMs,
  double baseline = 0.3,
  double jitterAmplitude = 0.6, // peaks at 0.9, well below 1.8 threshold
  double frequencyHz = 15.0, // jitter frequency
  int sampleRateHz = 60,
}) {
  final samples = <(double, int)>[];
  final dtMs = (1000 / sampleRateHz).round();
  final numSamples = (durationMs / dtMs).ceil();

  for (int i = 0; i < numSamples; i++) {
    final timeMs = startTimeMs + i * dtMs;
    final t = i / sampleRateHz;
    final mag = baseline + jitterAmplitude * math.sin(2 * math.pi * frequencyHz * t).abs();
    samples.add((mag, timeMs));
  }

  return samples;
}

void main() {
  late PositionTrackingService service;

  setUp(() {
    service = PositionTrackingService(stepLength: 0.7);
    // Manually initialize internal state without starting real sensor streams.
    // We'll call processAccelSample directly.
  });

  /// Feed samples into the service and count how many steps were detected.
  int feedSamples(PositionTrackingService svc, List<(double, int)> samples) {
    int stepsBefore = svc.stepCount;
    for (final (mag, timeMs) in samples) {
      svc.processAccelSample(mag, timeMs);
    }
    return svc.stepCount - stepsBefore;
  }

  group('Step detection with LPF fix', () {
    test('single step waveform (peak 2.5) is detected', () {
      // Warm up with baseline for 500ms so LPF converges
      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      final step = generateStepWaveform(
        startTimeMs: 500,
        peakMag: 2.5,
      );
      final detected = feedSamples(service, step);

      // Need some trailing baseline for the falling edge to register
      final trailing = generateStationary(
        startTimeMs: 750,
        durationMs: 300,
        baseline: 0.3,
      );
      final totalDetected = detected + feedSamples(service, trailing);

      expect(totalDetected, 1);
    });

    test('stationary phone produces zero steps', () {
      final stationary = generateStationary(
        startTimeMs: 0,
        durationMs: 5000,
        baseline: 0.3,
        noiseAmplitude: 0.15,
      );
      final steps = feedSamples(service, stationary);
      expect(steps, 0);
    });

    test('hand jitter below threshold produces zero steps', () {
      final jitter = generateJitter(
        startTimeMs: 0,
        durationMs: 5000,
        jitterAmplitude: 0.6, // peak = 0.3 + 0.6 = 0.9, well below 1.8
      );
      final steps = feedSamples(service, jitter);
      expect(steps, 0);
    });

    test('10 steps of walking detected close to 10', () {
      // Warm up
      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      // 10 steps at 500ms intervals
      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 10,
        peakMag: 2.5,
        stepPeriodMs: 500,
      );
      feedSamples(service, walking);

      // Trailing baseline
      final trailing = generateStationary(
        startTimeMs: 5500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      // Allow some tolerance: 8-10 steps detected (first may be missed during LPF warmup)
      expect(service.stepCount, greaterThanOrEqualTo(8));
      expect(service.stepCount, lessThanOrEqualTo(11));
    });

    test('20 steps of brisk walking (400ms interval) mostly detected', () {
      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 20,
        peakMag: 2.3,
        stepPeriodMs: 400,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 8500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      // At 400ms intervals with 350ms cooldown, most should be detected
      expect(service.stepCount, greaterThanOrEqualTo(15));
    });

    test('weak steps (peak 2.0) are still detected', () {
      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 5,
        peakMag: 2.0,
        stepPeriodMs: 600,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 3500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      expect(service.stepCount, greaterThanOrEqualTo(3));
    });

    test('very weak steps (peak 1.5) below threshold are NOT detected', () {
      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 10,
        peakMag: 1.5, // below 1.8 threshold
        stepPeriodMs: 500,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 5500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      expect(service.stepCount, 0);
    });

    test('LPF prevents high-frequency noise from triggering false steps', () {
      // Jitter with peaks above threshold (1.9 m/s²) but high frequency
      final jitter = generateJitter(
        startTimeMs: 0,
        durationMs: 3000,
        jitterAmplitude: 1.6, // peaks at 0.3 + 1.6 = 1.9, just above threshold raw
        frequencyHz: 20.0, // 20 Hz — should be filtered by LPF
      );
      final steps = feedSamples(service, jitter);

      // High-frequency jitter: the LPF smooth state tracking should prevent
      // most false triggers even though raw peaks exceed threshold.
      // Some may leak through at transitions, but should be very few.
      expect(steps, lessThan(3));
    });
  });

  group('A step with two bumps', () {
    /// The heel and the push-off: two peaks above the threshold, 180 ms apart.
    List<(double, int)> twoBumps({required int steps, required int hz}) {
      const periodMs = 700;
      double bump(double ms, double at, double height) =>
          height * math.exp(-math.pow((ms - at) / 45, 2));
      return [
        for (var ms = 0; ms < steps * periodMs; ms += 1000 ~/ hz)
          (
            0.3 +
                bump((ms % periodMs).toDouble(), 200, 3.2) +
                bump((ms % periodMs).toDouble(), 380, 2.4),
            1000 + ms
          ),
      ];
    }

    for (final hz in [15, 25, 50, 100]) {
      test('counts once at $hz readings per second', () {
        feedSamples(service, twoBumps(steps: 30, hz: hz));
        expect(service.stepCount, inInclusiveRange(29, 31));
      });
    }

    test('a peak that came too early is forgotten', () {
      feedSamples(service, [
        (0.2, 1000), (3.0, 1020), (0.2, 1040), // counts
        (0.2, 1200), (3.0, 1220), (0.2, 1240), // too early
        (0.2, 1500), (0.9, 1520), (0.2, 1540), // only a tremble
      ]);
      expect(service.stepCount, 1);
    });
  });

  group('Rotation gating', () {
    test('turning in place rejects borderline steps', () {
      // Simulate high angular velocity (turning in place at ~86°/s)
      // Effective threshold: 1.8 + (1.5 - 0.5) * 1.5 = 3.3
      service.smoothedAngularVelocityForTest = 1.5;

      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      // Steps with peak 2.0 — above base threshold (1.8) but below
      // rotation-boosted threshold (3.3)
      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 5,
        peakMag: 2.0,
        stepPeriodMs: 600,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 3500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      expect(service.stepCount, 0);
    });

    test('normal walking unaffected by low angular velocity', () {
      // Low angular velocity (gentle walking turn, below 0.5 threshold)
      // Effective threshold: 1.8 (no boost)
      service.smoothedAngularVelocityForTest = 0.3;

      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 10,
        peakMag: 2.5,
        stepPeriodMs: 500,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 5500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      expect(service.stepCount, greaterThanOrEqualTo(8));
      expect(service.stepCount, lessThanOrEqualTo(11));
    });

    test('strong steps during rotation still detected', () {
      // Moderate rotation (1.0 rad/s ≈ 57°/s, like turning a corner)
      // Effective threshold: 1.8 + (1.0 - 0.5) * 1.5 = 2.55
      service.smoothedAngularVelocityForTest = 1.0;

      final warmup = generateStationary(
        startTimeMs: 0,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, warmup);

      // Peak 4.0 — well above boosted threshold of 2.55
      final walking = generateWalking(
        startTimeMs: 500,
        numSteps: 5,
        peakMag: 4.0,
        stepPeriodMs: 600,
      );
      feedSamples(service, walking);

      final trailing = generateStationary(
        startTimeMs: 3500,
        durationMs: 500,
        baseline: 0.3,
      );
      feedSamples(service, trailing);

      expect(service.stepCount, greaterThanOrEqualTo(3));
    });
  });
}
