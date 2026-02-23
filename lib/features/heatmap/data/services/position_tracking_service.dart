import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Tracks user position via dead reckoning: step detection + compass heading.
///
/// Each detected step moves the position by [stepLength] meters in the
/// current compass heading direction.
class PositionTrackingService {
  double _x = 0;
  double _y = 0;
  double _headingRad = 0; // radians, 0 = north, clockwise
  int _stepCount = 0;
  double stepLength;

  StreamSubscription<CompassEvent>? _compassSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;

  final _positionController = StreamController<Offset>.broadcast();
  final _stepController = StreamController<int>.broadcast();

  /// Current position stream (x, y) in meters from start.
  Stream<Offset> get positionStream => _positionController.stream;

  /// Step count stream.
  Stream<int> get stepStream => _stepController.stream;

  /// Current position.
  Offset get position => Offset(_x, _y);

  /// Current heading in degrees (0 = north, clockwise).
  double get headingDeg => _headingRad * 180 / math.pi;

  /// Total steps detected.
  int get stepCount => _stepCount;

  PositionTrackingService({this.stepLength = 0.7});

  // ── Step detection state (accelerometer-based) ──
  // We detect steps by looking for peaks in the accelerometer magnitude.
  static const _stepThreshold = 1.8; // m/s² above gravity-compensated baseline
  static const _stepCooldownMs = 350; // min ms between steps
  int _lastStepMs = 0;
  double _prevMagnitude = 0;
  bool _rising = false;

  void start() {
    _x = 0;
    _y = 0;
    _stepCount = 0;
    _headingRad = 0;
    _lastStepMs = 0;
    _prevMagnitude = 0;
    _rising = false;

    // Compass heading
    _compassSub = FlutterCompass.events?.listen((event) {
      if (event.heading != null) {
        _headingRad = event.heading! * math.pi / 180;
      }
    });

    // Step detection via user accelerometer (gravity removed)
    _accelSub =
        userAccelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
            .listen(_onAccelEvent);

    _positionController.add(Offset(_x, _y));
    _stepController.add(_stepCount);
  }

  void _onAccelEvent(UserAccelerometerEvent event) {
    final mag =
        math.sqrt(event.x * event.x + event.y * event.y + event.z * event.z);

    final now = DateTime.now().millisecondsSinceEpoch;

    // Detect peak: was rising, now falling, above threshold
    if (_rising && mag < _prevMagnitude && _prevMagnitude > _stepThreshold) {
      if (now - _lastStepMs > _stepCooldownMs) {
        _lastStepMs = now;
        _onStep();
      }
    }

    _rising = mag > _prevMagnitude;
    _prevMagnitude = mag;
  }

  void _onStep() {
    _stepCount++;

    // Move position in the compass heading direction.
    // Heading: 0° = north (+y), 90° = east (+x).
    // In our coordinate system: x = east, y = north.
    _x += stepLength * math.sin(_headingRad);
    _y += stepLength * math.cos(_headingRad);

    _positionController.add(Offset(_x, _y));
    _stepController.add(_stepCount);

    debugPrint(
        '[HEATMAP] Step #$_stepCount  heading=${headingDeg.toStringAsFixed(0)}°  '
        'pos=(${_x.toStringAsFixed(2)}, ${_y.toStringAsFixed(2)})');
  }

  void stop() {
    _compassSub?.cancel();
    _compassSub = null;
    _accelSub?.cancel();
    _accelSub = null;
  }

  void dispose() {
    stop();
    _positionController.close();
    _stepController.close();
  }
}
