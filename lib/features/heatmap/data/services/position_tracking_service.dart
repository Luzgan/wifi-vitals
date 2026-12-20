import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'accuracy_estimator.dart';
import 'heading_filter.dart';
import 'step_validator.dart';
import 'yaw_rate.dart';

/// Tracks where the user walks, counted in steps from the starting point.
///
/// Every detected step moves the position by [stepLength] meters in the
/// direction the top of the phone points in:
///
///   x += step length * sin(heading)     (east)
///   y += step length * cos(heading)     (north)
///
/// Nothing else ever changes the position. Errors are not corrected while
/// walking, they are only estimated (see [AccuracyEstimator]).
class PositionTrackingService {
  PositionTrackingService({this.stepLength = 0.7});

  double stepLength;

  double _x = 0;
  double _y = 0;
  int _stepCount = 0;
  double _distanceWalked = 0;

  StreamSubscription<CompassEvent>? _compassSub;
  StreamSubscription<MagnetometerEvent>? _magnetometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<AccelerometerEvent>? _gravitySub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;

  final _positionController = StreamController<Offset>.broadcast();

  /// The new position after every step, in meters from the start.
  Stream<Offset> get positionStream => _positionController.stream;

  Offset get position => Offset(_x, _y);

  /// Current heading in degrees, clockwise. 0 is north, or the direction at
  /// the start on a phone without a compass.
  double get headingDeg => headingFilter.headingDeg;

  int get stepCount => _stepCount;

  /// Meters walked so far.
  double get distanceWalked => _distanceWalked;

  /// How far the real position may be from [position], in meters.
  double get accuracyRadius => AccuracyEstimator.radius(
        walked: _distanceWalked,
        fromStart: position.distance,
      );

  // ── Sensors the phone has ──
  bool _hasAccelerometer = true;
  bool _hasGyroscope = true;
  bool _hasMagnetometer = true;
  bool _compassWorks = true;

  bool get hasAccelerometer => _hasAccelerometer;
  bool get hasGyroscope => _hasGyroscope;
  bool get hasCompass => _hasMagnetometer && _compassWorks;

  // ── Step detection ──
  // A step is a peak in how hard the phone is shaken. The smoothed signal
  // tells when a peak is over, the raw signal tells how high it was.
  static const _samplingPeriod = SensorInterval.gameInterval; // 50 per second
  static const _stepThreshold = 1.8; // m/s², without gravity
  static const _stepCooldownMs = 350; // shortest time between two steps
  static const _smoothing = 0.3; // share of each new reading
  int _lastStepMs = 0;
  double _filteredMagnitude = 0;
  double _prevFilteredMag = 0;
  double _rawPeakMag = 0; // highest raw value since the signal began to rise
  bool _rising = false;

  // ── Turning on the spot ──
  // Turning shakes the phone too. While it turns faster than 0.5 rad/s
  // (29 degrees per second), a step has to be a stronger peak to count.
  static const _rotationThresholdRadPerSec = 0.5;
  static const _rotationGain = 1.5; // m/s² per rad/s above the threshold
  static const _maxRotationBoost = 3.0; // m/s²
  static const _rotationSmoothing = 0.15; // share of each new reading
  double _smoothedAngularVelocity = 0;

  final _yawRate = YawRate();
  final _validator = StepValidator();

  /// Turns sensor readings into a heading. Visible so that tests can walk in
  /// a chosen direction without sensors.
  @visibleForTesting
  final headingFilter = HeadingFilter();

  /// Set the turning speed without a real gyroscope.
  @visibleForTesting
  set smoothedAngularVelocityForTest(double v) => _smoothedAngularVelocity = v;

  /// Begin a new walk at (0, 0).
  void start() {
    stop();
    _x = 0;
    _y = 0;
    _stepCount = 0;
    _distanceWalked = 0;
    _hasAccelerometer = true;
    _hasGyroscope = true;
    _hasMagnetometer = true;
    _compassWorks = true;
    _smoothedAngularVelocity = 0;
    _yawRate.reset();
    headingFilter.reset();
    _forgetLastSteps();

    listenToDirection();
    listenToSteps();
  }

  /// Stop counting steps. Turns are still followed, so the direction is right
  /// when the walk goes on.
  void pause() {
    _accelSub?.cancel();
    _accelSub = null;
  }

  /// Go on from the position where [pause] was called.
  void resume() {
    _forgetLastSteps();
    // The phone may have been in the background, where sensors are silent.
    headingFilter.alignToNextCompass();
    listenToSteps();
  }

  /// Stop all sensors. The position stays readable.
  void stop() {
    pause();
    _compassSub?.cancel();
    _compassSub = null;
    _magnetometerSub?.cancel();
    _magnetometerSub = null;
    _gyroSub?.cancel();
    _gyroSub = null;
    _gravitySub?.cancel();
    _gravitySub = null;
  }

  void dispose() {
    stop();
    _positionController.close();
  }

  void _forgetLastSteps() {
    _lastStepMs = 0;
    _filteredMagnitude = 0;
    _prevFilteredMag = 0;
    _rawPeakMag = 0;
    _rising = false;
    _validator.reset();
  }

  @protected
  void listenToDirection() {
    // On an Android phone without a magnetometer the compass plugin does not
    // fail. It reports north all the time, so the sensor is checked directly.
    _magnetometerSub = magnetometerEventStream(
      samplingPeriod: SensorInterval.normalInterval,
    ).listen(
      (_) {
        _magnetometerSub?.cancel();
        _magnetometerSub = null;
      },
      onError: (Object error) {
        _hasMagnetometer = false;
        debugPrint('[HEATMAP] No compass: $error');
      },
      cancelOnError: true,
    );

    final compass = FlutterCompass.events;
    if (compass == null) {
      _compassWorks = false;
    } else {
      _compassSub = compass.listen(
        (event) => onCompassReading(event.heading),
        onError: (Object error) {
          _compassWorks = false;
          debugPrint('[HEATMAP] No compass: $error');
        },
      );
    }

    _gravitySub = accelerometerEventStream(
      samplingPeriod: SensorInterval.uiInterval, // 15 per second
    ).listen(
      (event) => _yawRate.updateGravity(event.x, event.y, event.z),
      // Without it the phone is taken as held flat.
      onError: (Object error) => debugPrint('[HEATMAP] No gravity: $error'),
      cancelOnError: true,
    );

    _gyroSub = gyroscopeEventStream(
      samplingPeriod: _samplingPeriod,
    ).listen(
      (event) => _onGyroscope(
        event.x,
        event.y,
        event.z,
        event.timestamp.microsecondsSinceEpoch,
      ),
      onError: (Object error) {
        _hasGyroscope = false;
        debugPrint('[HEATMAP] No gyroscope: $error');
      },
      cancelOnError: true,
    );
  }

  @protected
  void listenToSteps() {
    _accelSub = userAccelerometerEventStream(
      samplingPeriod: _samplingPeriod,
    ).listen(
      (event) => processAccelSample(
        math.sqrt(event.x * event.x + event.y * event.y + event.z * event.z),
        event.timestamp.millisecondsSinceEpoch,
      ),
      onError: (Object error) {
        _hasAccelerometer = false;
        debugPrint('[HEATMAP] No accelerometer: $error');
      },
      cancelOnError: true,
    );
  }

  /// Use a compass reading in degrees. Null means the compass has none.
  @visibleForTesting
  void onCompassReading(double? headingDeg) {
    if (!_hasMagnetometer) return;
    if (headingDeg == null || !headingDeg.isFinite) {
      _compassWorks = false;
      return;
    }
    _compassWorks = true;
    headingFilter.updateCompass(headingDeg * math.pi / 180);
  }

  void _onGyroscope(double x, double y, double z, int timestampUs) {
    final clockwise = _yawRate.clockwise(x, y, z);
    _smoothedAngularVelocity = _rotationSmoothing * clockwise.abs() +
        (1 - _rotationSmoothing) * _smoothedAngularVelocity;
    headingFilter.updateGyro(clockwise, timestampUs);
  }

  /// Look for a step in one reading of how hard the phone is shaken.
  @visibleForTesting
  void processAccelSample(double rawMag, int timestampMs) {
    _filteredMagnitude =
        _smoothing * rawMag + (1 - _smoothing) * _filteredMagnitude;

    final turningTooFast =
        math.max(0.0, _smoothedAngularVelocity - _rotationThresholdRadPerSec);
    final threshold = _stepThreshold +
        math.min(turningTooFast * _rotationGain, _maxRotationBoost);

    final peakIsOver = _rising && _filteredMagnitude < _prevFilteredMag;
    if (peakIsOver) {
      if (_rawPeakMag > threshold &&
          timestampMs - _lastStepMs > _stepCooldownMs) {
        _lastStepMs = timestampMs;
        _onStep(timestampMs);
      }
      // Forget the peak even when it did not count. Otherwise the next tiny
      // bump would be judged by this one's height and count as a step.
      _rawPeakMag = 0;
    }

    _rising = _filteredMagnitude > _prevFilteredMag;
    _prevFilteredMag = _filteredMagnitude;
    if (_rising && rawMag > _rawPeakMag) _rawPeakMag = rawMag;
  }

  void _onStep(int timestampMs) {
    final length = _validator.validateStep(stepLength, timestampMs);
    if (length == null) return;

    final heading = headingFilter.headingRad;
    _stepCount++;
    _distanceWalked += length;
    _x += length * math.sin(heading);
    _y += length * math.cos(heading);
    headingFilter.markStep();

    _positionController.add(position);
  }
}
