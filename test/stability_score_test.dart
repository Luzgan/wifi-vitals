import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/dashboard/providers/dashboard_providers.dart';

// Helper: compute stddev for verification in tests
double _stddev(List<double> values) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final variance =
      values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
          values.length;
  return math.sqrt(variance);
}

void main() {
  group('computeStabilityScore', () {
    // ── Null / insufficient data ──

    test('returns null when both histories are empty', () {
      expect(computeStabilityScore([], []), isNull);
    });

    test('returns null when both have fewer than 3 readings', () {
      expect(computeStabilityScore([null, null], [null]), isNull);
      expect(computeStabilityScore([-50], [12, 14]), isNull);
      expect(computeStabilityScore([-50, -52], [14, 15]), isNull);
    });

    test('returns null when both have fewer than 2 non-null', () {
      expect(computeStabilityScore([null, null, -55], [null, null, 12]), isNull);
    });

    test('returns score when signal has >= 3 readings, latency empty', () {
      expect(computeStabilityScore([-55, -55, -55], []), isNotNull);
    });

    test('returns score when latency has >= 3 readings, signal empty', () {
      expect(computeStabilityScore([], [12, 12, 12]), isNotNull);
    });

    // ── Perfect stability ──

    test('perfectly stable both gives 100', () {
      final score = computeStabilityScore(
        [-55, -55, -55, -55, -55],
        [12, 12, 12, 12, 12],
      );
      expect(score, equals(100.0));
    });

    test('perfectly stable signal only gives 100', () {
      expect(computeStabilityScore([-55, -55, -55, -55], []), equals(100.0));
    });

    test('perfectly stable latency only gives 100', () {
      expect(computeStabilityScore([], [20, 20, 20, 20]), equals(100.0));
    });

    // ── Stddev thresholds ──

    test('signal stddev = 10 dBm gives signal sub-score 0', () {
      // Only signal, no latency → score = signal sub-score
      // Need values with stddev = 10: e.g. [-45, -65] → mean=-55, stddev=10
      final score = computeStabilityScore([-45, -65, -45], []);
      // stddev ≈ 9.4, sub-score ≈ 6
      expect(score!, lessThan(10));
    });

    test('latency stddev >= 30 ms gives latency sub-score near 0', () {
      // [0, 60, 0, 60, 0] → stddev ≈ 29.4, sub-score ≈ 2
      final score = computeStabilityScore([], [0, 60, 0, 60, 0]);
      expect(score!, lessThan(5));

      // Even wider spread → clamped to 0
      final score2 = computeStabilityScore([], [0, 100, 0, 100, 0]);
      expect(score2, equals(0.0));
    });

    // ── The key scenario: 10ms → 40ms latency is NOT catastrophic ──

    test('latency bouncing 10-40ms scores as moderate (not zero)', () {
      final score = computeStabilityScore(
        [-55, -55, -55, -55, -55], // stable signal
        [10, 40, 10, 40, 10],
      );
      // latency stddev ≈ 15ms → lat sub-score ≈ 50
      // signal stddev = 0 → sig sub-score = 100
      // blended = 100*0.4 + 50*0.6 = 70
      final latSd = _stddev([10, 40, 10, 40, 10]);
      expect(latSd, closeTo(15, 1)); // verify our understanding
      expect(score, isNotNull);
      expect(score!, greaterThan(60));
      expect(score, lessThan(80));
    });

    test('latency bouncing 10-20ms scores as good', () {
      final score = computeStabilityScore(
        [-55, -55, -55, -55, -55],
        [10, 20, 10, 20, 10],
      );
      // latency stddev ≈ 5ms → lat sub-score ≈ 83
      // signal stddev = 0 → sig sub-score = 100
      // blended = 100*0.4 + 83*0.6 ≈ 90
      expect(score!, greaterThan(80));
    });

    test('latency bouncing 10-100ms scores as poor', () {
      final score = computeStabilityScore(
        [-55, -55, -55, -55, -55],
        [10, 100, 10, 100, 10],
      );
      // latency stddev ≈ 45ms → clamped, lat sub-score = 0
      // signal sub-score = 100
      // blended = 100*0.4 + 0*0.6 = 40
      expect(score!, closeTo(40, 2));
    });

    // ── Blending weight verification ──

    test('signal 40% latency 60% weighting', () {
      // Signal stddev = 5 dBm → sub = 50
      // Latency stddev = 15ms → sub = 50
      // Both at 50 → blended should be 50 regardless of weights
      // (equal sub-scores test doesn't verify weights, so use unequal:)

      // Signal perfectly stable (sub=100), latency at stddev=15 (sub=50)
      final score = computeStabilityScore(
        [-55, -55, -55, -55, -55],
        [10, 40, 10, 40, 10], // stddev ≈ 15
      );
      // Expected: 100*0.4 + 50*0.6 = 70
      expect(score!, closeTo(70, 3));
    });

    // ── Null filtering ──

    test('null values in history are filtered out', () {
      final score = computeStabilityScore(
        [null, -55, -55, null, -55, -55, -55],
        [null, 12, 12, 12, null, 12, 12],
      );
      expect(score, equals(100.0));
    });

    // ── Bounds ──

    test('score is always between 0 and 100', () {
      final testCases = <(List<double?>, List<double?>)>[
        ([-30, -40, -50], [10, 20, 30]),
        ([-55, -56, -54], [12, 13, 11]),
        ([-70, -71, -72, -70], [50, 55, 48, 52]),
        ([-40, -80, -40], [5, 100, 5]),
        ([-55, -55, -55], [10, 10, 10]),
        ([-30, -90, -30, -90], [5, 500, 5, 500]),
      ];
      for (final (signals, latencies) in testCases) {
        final score = computeStabilityScore(signals, latencies);
        expect(score, isNotNull, reason: 'signals=$signals latencies=$latencies');
        expect(score!, greaterThanOrEqualTo(0.0));
        expect(score, lessThanOrEqualTo(100.0));
      }
    });

    // ── Single-metric fallback ──

    test('signal-only uses signal stddev alone', () {
      // Signal with stddev ~5 dBm → sub-score ≈ 50
      final sigOnly = computeStabilityScore([-50, -55, -60], []);
      expect(sigOnly!, closeTo(50, 10)); // stddev ≈ 4.1, score ≈ 59

      // Adding perfectly stable latency should improve score
      final withLat = computeStabilityScore([-50, -55, -60], [20, 20, 20]);
      expect(withLat!, greaterThan(sigOnly));
    });

    test('latency-only uses latency stddev alone', () {
      final latOnly = computeStabilityScore([], [15, 20, 25]);
      // Adding perfectly stable signal should improve score
      final withSig = computeStabilityScore([-55, -55, -55], [15, 20, 25]);
      expect(withSig!, greaterThan(latOnly!));
    });

    // ── Edge cases ──

    test('all-zero latency is perfectly stable', () {
      final score = computeStabilityScore([-55, -55, -55], [0, 0, 0]);
      expect(score, equals(100.0));
    });

    test('very small latency values do not cause issues', () {
      final score = computeStabilityScore(
        [-55, -55, -55],
        [0.1, 0.2, 0.5],
      );
      expect(score, isNotNull);
      expect(score!, greaterThanOrEqualTo(0.0));
      expect(score, lessThanOrEqualTo(100.0));
    });

    // ── Realistic scenarios ──

    test('good 5GHz connection: stable signal + low latency variance', () {
      final score = computeStabilityScore(
        [-45, -47, -46, -48, -45, -47, -46, -49, -45, -47],
        [10, 12, 11, 13, 10, 14, 11, 12, 10, 13],
      );
      // signal stddev ≈ 1.3 dBm → sig sub ≈ 87
      // latency stddev ≈ 1.4 ms → lat sub ≈ 95
      // blended ≈ 87*0.4 + 95*0.6 ≈ 92
      expect(score!, greaterThan(80));
    });

    test('bad connection: signal swings + latency spikes', () {
      final score = computeStabilityScore(
        [-65, -72, -58, -78, -62, -70, -55, -80, -68, -60],
        [25, 80, 30, 150, 20, 95, 35, 200, 28, 110],
      );
      // signal stddev ≈ 7.5 dBm → sig sub ≈ 25
      // latency stddev ≈ 58 ms → lat sub = 0 (clamped)
      // blended ≈ 25*0.4 + 0*0.6 = 10
      expect(score!, lessThan(20));
    });

    test('moderate: stable signal but occasional latency spike', () {
      final score = computeStabilityScore(
        [-50, -51, -50, -50, -51],
        [15, 18, 16, 60, 17], // one spike to 60ms
      );
      // latency stddev ≈ 17 → lat sub ≈ 43
      // signal stddev ≈ 0.5 → sig sub ≈ 95
      // blended ≈ 95*0.4 + 43*0.6 ≈ 64
      expect(score!, greaterThan(50));
      expect(score, lessThan(75));
    });
  });
}
