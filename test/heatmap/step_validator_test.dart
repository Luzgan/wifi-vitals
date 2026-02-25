import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/step_validator.dart';

void main() {
  late StepValidator validator;

  setUp(() {
    validator = StepValidator();
  });

  group('StepValidator', () {
    // ── First step ──

    test('first step is always accepted', () {
      final result = validator.validateStep(0.7, 1000);
      expect(result, isNotNull);
      expect(result, 0.7);
    });

    // ── Step length clamping ──

    test('step length > maxStepLength is clamped to 1.0m', () {
      final result = validator.validateStep(1.5, 1000);
      expect(result, 1.0);
    });

    test('step length at exactly maxStepLength passes unchanged', () {
      final result = validator.validateStep(1.0, 1000);
      expect(result, 1.0);
    });

    test('normal step length passes unchanged', () {
      final result = validator.validateStep(0.7, 1000);
      expect(result, 0.7);
    });

    // ── Minimum interval ──

    test('step within minStepInterval is rejected', () {
      validator.validateStep(0.7, 1000); // first step accepted
      final result = validator.validateStep(0.7, 1100); // 100ms later
      expect(result, isNull);
      expect(validator.rejectedCount, 1);
    });

    test('step at exactly minStepInterval is rejected by speed check', () {
      // 250ms interval with 0.7m step → 2.8 m/s > maxSpeed (2.0)
      // The interval check passes (250 < 250 is false),
      // but the rolling speed check rejects it.
      validator.validateStep(0.7, 1000);
      final result = validator.validateStep(0.7, 1250); // exactly 250ms
      expect(result, isNull);
    });

    test('step just after minStepInterval is accepted (small step)', () {
      // Use small step (0.4m) to isolate interval check from speed check.
      // 251ms interval: passes interval (251 > 250).
      // Speed: 0.4/0.251 = 1.59 m/s < maxSpeed (2.0) → accepted.
      validator.validateStep(0.4, 1000);
      final result = validator.validateStep(0.4, 1251); // 251ms
      expect(result, isNotNull);
    });

    // ── Normal walking pace ──

    test('normal walking at 500ms intervals all accepted', () {
      int accepted = 0;
      for (int i = 0; i < 20; i++) {
        final result = validator.validateStep(0.7, 1000 + i * 500);
        if (result != null) accepted++;
      }
      expect(accepted, 20);
      expect(validator.rejectedCount, 0);
    });

    test('brisk walking at 400ms intervals all accepted', () {
      // 400ms intervals, 0.7m step = 1.75 m/s < 2.0 maxSpeed
      int accepted = 0;
      for (int i = 0; i < 10; i++) {
        final result = validator.validateStep(0.7, 1000 + i * 400);
        if (result != null) accepted++;
      }
      expect(accepted, 10);
    });

    // ── Speed limit ──

    test('steps at cooldown minimum (350ms) with 0.7m do not exceed maxSpeed', () {
      // 350ms interval, 0.7m step = 2.0 m/s, check is strictly > 2.0
      int accepted = 0;
      for (int i = 0; i < 10; i++) {
        final result = validator.validateStep(0.7, 1000 + i * 350);
        if (result != null) accepted++;
      }
      // Speed = 0.7/0.35 = 2.0, which is NOT > 2.0, so all should pass
      expect(accepted, 10);
    });

    test('very fast steps (300ms) with large step length are rejected by speed check', () {
      // 300ms interval, 0.9m step = 3.0 m/s > 2.0 maxSpeed
      // First step always accepted, subsequent may be rejected
      validator.validateStep(0.9, 1000); // accepted
      validator.validateStep(0.9, 1300); // 300ms, speed check kicks in

      // After a few rapid steps, the speed window should reject
      int rejected = 0;
      for (int i = 2; i < 10; i++) {
        final result = validator.validateStep(0.9, 1000 + i * 300);
        if (result == null) rejected++;
      }
      expect(rejected, greaterThan(0));
    });

    // ── Reset ──

    test('reset clears all state', () {
      validator.validateStep(0.7, 1000);
      validator.validateStep(0.7, 1100); // rejected
      expect(validator.rejectedCount, 1);

      validator.reset();
      expect(validator.rejectedCount, 0);

      // First step after reset should be accepted
      final result = validator.validateStep(0.7, 2000);
      expect(result, isNotNull);
    });

    // ── Custom parameters ──

    test('custom validator with relaxed speed limit accepts fast steps', () {
      final fast = StepValidator(maxSpeed: 5.0, minStepIntervalMs: 100);
      int accepted = 0;
      for (int i = 0; i < 10; i++) {
        final result = fast.validateStep(0.7, 1000 + i * 200);
        if (result != null) accepted++;
      }
      expect(accepted, 10);
    });
  });
}
