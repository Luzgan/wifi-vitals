import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_measure/features/heatmap/data/services/position_tracking_service.dart';

import 'fake_phone.dart';

/// Whole walks, from the phone's sensors to the position on the map.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const stepLength = 0.7;
  late PositionTrackingService service;

  setUp(() => service = PositionTrackingService(stepLength: stepLength));
  tearDown(() => service.dispose());

  Future<void> begin(FakePhone phone) async {
    phone.install();
    service.start();
    await phone.settle();
    await phone.stand(0.5);
  }

  void expectAt(double x, double y, {double within = 0.5}) {
    expect((service.position - Offset(x, y)).distance, lessThan(within),
        reason: 'is at ${service.position}, should be at ($x, $y)');
  }

  test('every step counts once', () async {
    final phone = FakePhone();
    await begin(phone);
    await phone.walk(40);
    expect(service.stepCount, inInclusiveRange(39, 40));
    expectAt(0, 40 * stepLength, within: 1);
  });

  test('standing still and turning on the spot is not walking', () async {
    final phone = FakePhone();
    await begin(phone);
    await phone.stand(5);
    await phone.turn(180);
    await phone.turn(-180);
    expect(service.stepCount, 0);
    expectAt(0, 0, within: 0.01);
  });

  test('walking a room in rows keeps the rows apart', () async {
    final phone = FakePhone(headingDeg: 90);
    await begin(phone);

    // 6 rows of 15 steps, 2 steps apart.
    var turn = -90.0;
    for (var row = 0; row < 6; row++) {
      await phone.walk(15);
      if (row == 5) break;
      await phone.turn(turn);
      await phone.walk(2);
      await phone.turn(turn);
      turn = -turn;
    }

    // The last row goes west and ends above the start.
    expect(service.stepCount, inInclusiveRange(98, 100));
    expectAt(0, 10 * stepLength, within: 1);
    expect(service.accuracyRadius, greaterThan(1));
  });

  for (final tilt in [0.0, 45.0]) {
    test('without a compass, phone raised $tilt degrees, a square closes',
        () async {
      final phone = FakePhone(hasCompass: false, tiltDeg: tilt);
      await begin(phone);
      expect(service.hasCompass, isFalse);
      expect(service.hasGyroscope, isTrue);

      await phone.walk(10);
      expectAt(0, 10 * stepLength, within: 0.8);
      await phone.turn(90);
      await phone.walk(10);
      expectAt(10 * stepLength, 10 * stepLength, within: 1);
      await phone.turn(90);
      await phone.walk(10);
      await phone.turn(90);
      await phone.walk(10);
      expectAt(0, 0, within: 1);
    });
  }

  test('without a gyroscope the compass alone is enough', () async {
    final phone = FakePhone(hasGyroscope: false);
    await begin(phone);
    expect(service.hasGyroscope, isFalse);
    expect(service.hasCompass, isTrue);

    await phone.walk(10);
    await phone.turn(90);
    await phone.stand(3); // the compass needs a moment to take over
    await phone.walk(10);
    expectAt(10 * stepLength, 10 * stepLength, within: 1);
  });

  test('a walk goes on where it was paused, also after a turn', () async {
    final phone = FakePhone();
    await begin(phone);
    await phone.walk(10);
    final before = service.position;

    service.pause();
    await phone.settle();
    await phone.walk(5); // steps during the pause do not count
    await phone.turn(90);
    expect(service.position, before);

    service.resume();
    await phone.settle();
    await phone.walk(10);
    expectAt(10 * stepLength, before.dy, within: 1);
    expect(service.stepCount, inInclusiveRange(18, 20));
  });

  test('a bent compass during a short pause does not turn the path', () async {
    final phone = FakePhone();
    await begin(phone);
    await phone.walk(10);
    service.pause();
    await phone.settle();
    service.resume();
    service.onCompassReading(80); // one wrong reading next to a fridge
    await phone.settle();
    await phone.walk(10);
    expectAt(0, 20 * stepLength, within: 1);
  });

  test('stopping turns every sensor off and keeps the position', () async {
    final phone = FakePhone();
    await begin(phone);
    await phone.walk(10);
    service.stop();
    await phone.settle();
    expect(phone.sensorsAreOff, isTrue);
    expectAt(0, 10 * stepLength, within: 0.8);
  });

  test('an empty compass reading marks the compass as missing', () async {
    await begin(FakePhone());
    expect(service.hasCompass, isTrue);
    service.onCompassReading(null);
    expect(service.hasCompass, isFalse);
  });
}
