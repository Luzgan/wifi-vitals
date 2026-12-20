import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone made of fake sensor channels, carried by a person who walks.
///
/// The readings go through the real sensor plugins, so a test sees the same
/// path from sensor to position as the app does.
class FakePhone {
  FakePhone({
    this.hasCompass = true,
    this.hasGyroscope = true,
    this.tiltDeg = 0,
    this.headingDeg = 0,
  });

  /// Whether the phone has a magnetometer. Without one the compass plugin
  /// reports north all the time on Android.
  final bool hasCompass;
  final bool hasGyroscope;

  /// How far the top of the phone is raised. 0 is flat, like on a table.
  final double tiltDeg;

  /// Direction the person faces, clockwise from north.
  double headingDeg;

  static const _hz = 50;
  static const _stepSeconds = 0.55;
  static const _sensors = 'dev.fluttercommunity.plus/sensors';

  final _sinks = <String, MockStreamHandlerEventSink>{};
  int _timeUs = 1000000000;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install() {
    _messenger.setMockMethodCallHandler(
        const MethodChannel('$_sensors/method'), (_) async => null);
    _mock('$_sensors/accelerometer');
    _mock('$_sensors/user_accel');
    _mock('$_sensors/gyroscope', missing: !hasGyroscope);
    _mock('$_sensors/magnetometer', missing: !hasCompass);
    _mock('hemanthraj/flutter_compass');
  }

  void _mock(String name, {bool missing = false}) {
    _messenger.setMockStreamHandler(
      EventChannel(name),
      MockStreamHandler.inline(
        onListen: (_, events) {
          if (missing) {
            events.error(code: 'NO_SENSOR', message: 'Sensor not found');
          } else {
            _sinks[name] = events;
          }
        },
        onCancel: (_) => _sinks.remove(name),
      ),
    );
  }

  bool get sensorsAreOff => _sinks.isEmpty;

  /// Let events travel from the channels to the listeners.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Stand still.
  Future<void> stand(double seconds) => _move(seconds);

  /// Walk straight ahead.
  Future<void> walk(int steps) => _move(steps * _stepSeconds, walking: true);

  /// Turn on the spot, clockwise, in one second.
  Future<void> turn(double degrees) => _move(1, turnDeg: degrees);

  Future<void> _move(
    double seconds, {
    bool walking = false,
    double turnDeg = 0,
  }) async {
    final samples = (seconds * _hz).round();
    final yaw = turnDeg / seconds * math.pi / 180; // clockwise
    final tilt = tiltDeg * math.pi / 180;
    for (var i = 0; i < samples; i++) {
      _timeUs += 1000000 ~/ _hz;
      headingDeg += turnDeg / samples;
      final time = _timeUs.toDouble();

      // Gravity and turns, split over the axes of the tilted phone.
      _send('$_sensors/accelerometer',
          [0.0, 9.81 * math.sin(tilt), 9.81 * math.cos(tilt), time]);
      _send('$_sensors/gyroscope',
          [0.0, -yaw * math.sin(tilt), -yaw * math.cos(tilt), time]);
      _send('hemanthraj/flutter_compass',
          [hasCompass ? (headingDeg + 180) % 360 - 180 : 0.0, 0.0, -1.0]);
      _send('$_sensors/user_accel',
          [0.0, 0.0, walking ? _gait(i / _hz % _stepSeconds) : 0.2, time]);
      if (i % 10 == 9) await settle();
    }
    await settle();
  }

  void _send(String channel, List<double> values) =>
      _sinks[channel]?.success(Float64List.fromList(values));

  /// How hard the phone is shaken during one step: the heel, then a smaller
  /// bump when the foot pushes off.
  static double _gait(double t) {
    double bump(double at, double height) =>
        height * math.exp(-math.pow((t - at) / 0.045, 2));
    return 0.3 + bump(0.15, 3.2) + bump(0.33, 2.0);
  }
}
