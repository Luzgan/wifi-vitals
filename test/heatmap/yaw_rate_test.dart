import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/yaw_rate.dart';

void main() {
  test('a phone that lies flat turns around its own axis', () {
    final yaw = YawRate()..updateGravity(0, 0, 9.81);
    // Sensors count a clockwise turn as negative.
    expect(yaw.clockwise(0, 0, -1), closeTo(1, 1e-9));
  });

  test('a raised phone shows the same turn', () {
    for (final tilt in [20, 45, 70, 90]) {
      final a = tilt * math.pi / 180;
      final yaw = YawRate()
        ..updateGravity(0, 9.81 * math.sin(a), 9.81 * math.cos(a));
      expect(yaw.clockwise(0, -math.sin(a), -math.cos(a)), closeTo(1, 1e-9),
          reason: 'raised $tilt degrees');
    }
  });

  test('tipping the phone is not a turn', () {
    final yaw = YawRate()..updateGravity(0, 0, 9.81);
    expect(yaw.clockwise(2, 0, 0), closeTo(0, 1e-9));
  });

  test('the shaking of steps averages out', () {
    final yaw = YawRate();
    for (var i = 0; i < 100; i++) {
      final shake = 3 * math.sin(i * 0.8);
      yaw.updateGravity(shake, 0, 9.81 + shake);
    }
    expect(yaw.clockwise(0, 0, -1), closeTo(1, 0.02));
  });
}
