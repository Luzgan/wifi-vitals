import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'drift_estimator.dart';
import 'heading_filter.dart';
import 'step_validator.dart';

/// Tracks user position via dead reckoning: step detection + compass heading.
///
/// Each detected step moves the position by [stepLength] meters in the
/// current compass heading direction.
///
/// Applies several filters for accuracy:
/// - Low-pass filter on accelerometer magnitude (reduces false step detections)
/// - Complementary filter fusing gyroscope + compass for heading (reduces zigzag)
/// - Step validation via [StepValidator] (rejects physically impossible steps)
/// - Real-time drift estimation via [DriftEstimator] (revisit correction)
class PositionTrackingService {
  double _x = 0;
  double _y = 0;
  double _headingRad = 0; // radians, 0 = north, clockwise
  int _stepCount = 0;
  double stepLength;

  StreamSubscription<CompassEvent>? _compassSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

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

  /// Estimated confidence radius in meters.
  /// Position is within this radius of the true location (grows with distance,
  /// shrinks when a revisit correction is applied).
  double get confidenceRadius => _driftEstimator.confidenceRadius;

  // ── Sensor availability flags ──
  bool _hasAccelerometer = true;
  bool _hasGyroscope = true;
  bool _hasCompass = true;

  /// Whether the accelerometer is available (step detection).
  bool get hasAccelerometer => _hasAccelerometer;

  /// Whether the gyroscope is available (smooth heading).
  bool get hasGyroscope => _hasGyroscope;

  /// Whether the compass/magnetometer is available (absolute heading).
  bool get hasCompass => _hasCompass;

  PositionTrackingService({this.stepLength = 0.7});

  // ── Step detection state (accelerometer-based) ──
  // We detect steps by looking for peaks in the accelerometer magnitude.
  // The filtered signal tracks rising/falling state (rejects jitter transitions),
  // while the RAW peak magnitude is compared against the threshold (preserves
  // sharp step peaks that the LPF would attenuate).
  static const _stepThreshold = 1.8; // m/s² above gravity-compensated baseline
  static const _stepCooldownMs = 350; // min ms between steps
  int _lastStepMs = 0;
  double _prevFilteredMag = 0; // previous filtered magnitude for rising/falling
  double _rawPeakMag = 0; // maximum raw magnitude during current rising phase
  bool _rising = false;

  // ── Low-pass filter on accelerometer magnitude ──
  // Single-pole IIR: filtered = alpha * raw + (1-alpha) * prev
  // At 60 Hz, alpha 0.3 → ~3.4 Hz cutoff. Used for smooth rising/falling
  // state tracking only — NOT for threshold comparison.
  static const _lpfAlpha = 0.3;
  double _filteredMagnitude = 0;

  // ── Complementary filter: gyroscope + compass ──
  // Gyro provides accurate short-term heading; compass corrects long-term drift.
  final _headingFilter = HeadingFilter();

  // ── Step validation ──
  final _validator = StepValidator();

  // ── Drift estimation & revisit correction ──
  final _driftEstimator = DriftEstimator();

  // ── Angular velocity gating for step threshold ──
  // When the phone is rotating (turning in place), body sway and centripetal
  // acceleration create artifacts that exceed the base step threshold. We boost
  // the threshold proportionally to angular velocity from the gyroscope.
  static const _rotationThresholdRadPerSec = 0.5; // below this, no boost
  static const _rotationGain = 1.5; // threshold boost per rad/s above min
  static const _maxRotationBoost = 3.0; // cap: threshold maxes at 4.8
  static const _angVelEmaAlpha = 0.15; // EMA smoothing for angular velocity
  double _smoothedAngularVelocity = 0;

  /// Set angular velocity for testing rotation gating without a real gyro.
  @visibleForTesting
  set smoothedAngularVelocityForTest(double v) => _smoothedAngularVelocity = v;

  // ── Diagnostic logging state ──
  int _accelSampleCount = 0;
  int _peakCount = 0;
  double _maxRawInWindow = 0;
  double _maxFilteredInWindow = 0;
  int _lastSummaryMs = 0;

  void start() {
    _x = 0;
    _y = 0;
    _stepCount = 0;
    _headingRad = 0;
    _lastStepMs = 0;
    _prevFilteredMag = 0;
    _rawPeakMag = 0;
    _rising = false;
    _filteredMagnitude = 0;
    _headingFilter.reset();
    _validator.reset();
    _driftEstimator.reset();
    _accelSampleCount = 0;
    _peakCount = 0;
    _maxRawInWindow = 0;
    _maxFilteredInWindow = 0;
    _lastSummaryMs = 0;
    _hasAccelerometer = true;
    _hasGyroscope = true;
    _hasCompass = true;
    _smoothedAngularVelocity = 0;

    // Compass feeds the complementary filter (low-frequency correction)
    final compassStream = FlutterCompass.events;
    if (compassStream != null) {
      _compassSub = compassStream.listen(
        (event) {
          if (event.heading != null) {
            final rawRad = event.heading! * math.pi / 180;
            _headingFilter.updateCompass(rawRad);
            _headingRad = _headingFilter.headingRad;
          }
        },
        onError: (error) {
          _hasCompass = false;
          debugPrint('[HEATMAP:HEAD] Compass unavailable: $error');
        },
      );
    } else {
      _hasCompass = false;
      debugPrint('[HEATMAP:HEAD] Compass unavailable: stream is null');
    }

    // Gyroscope feeds the complementary filter (high-frequency tracking)
    _gyroSub = gyroscopeEventStream(
      samplingPeriod: SensorInterval.uiInterval,
    ).listen(
      (event) {
        // Track smoothed angular velocity for step threshold gating
        _smoothedAngularVelocity = _angVelEmaAlpha * event.z.abs() +
            (1 - _angVelEmaAlpha) * _smoothedAngularVelocity;

        // Android gyro z: positive = counterclockwise (right-hand rule).
        // Our heading: clockwise = positive. Negate to match.
        _headingFilter.updateGyro(
          -event.z,
          DateTime.now().microsecondsSinceEpoch,
        );
        _headingRad = _headingFilter.headingRad;
      },
      onError: (error) {
        _hasGyroscope = false;
        debugPrint('[HEATMAP:HEAD] Gyroscope unavailable: $error');
      },
    );

    // Step detection via user accelerometer (gravity removed)
    _accelSub =
        userAccelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
            .listen(
      _onAccelEvent,
      onError: (error) {
        _hasAccelerometer = false;
        debugPrint('[HEATMAP:ACCEL] Accelerometer unavailable: $error');
      },
    );

    _positionController.add(Offset(_x, _y));
    _stepController.add(_stepCount);

    debugPrint(
        '[HEATMAP:ACCEL] Recording started: '
        'stepLength=${stepLength.toStringAsFixed(2)}m '
        'threshold=$_stepThreshold cooldown=${_stepCooldownMs}ms '
        'lpfAlpha=$_lpfAlpha '
        'rotThresh=$_rotationThresholdRadPerSec rotGain=$_rotationGain');
  }

  void _onAccelEvent(UserAccelerometerEvent event) {
    final rawMag =
        math.sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
    processAccelSample(rawMag, DateTime.now().millisecondsSinceEpoch);
  }

  /// Process a single accelerometer magnitude sample.
  ///
  /// Extracted from [_onAccelEvent] for testability. Uses the filtered signal
  /// for smooth rising/falling state tracking, but compares the raw peak
  /// against the threshold so sharp step spikes are not attenuated away.
  @visibleForTesting
  void processAccelSample(double rawMag, int timestampMs) {
    // LPF for smooth rising/falling state (rejects jitter state transitions)
    _filteredMagnitude = _lpfAlpha * rawMag + (1 - _lpfAlpha) * _filteredMagnitude;

    // Dynamic step threshold: boost when phone is rotating to reject
    // body-sway artifacts that masquerade as steps during turning in place.
    final rotationExcess =
        (_smoothedAngularVelocity - _rotationThresholdRadPerSec).clamp(0.0, double.infinity);
    final rotationBoost = (rotationExcess * _rotationGain).clamp(0.0, _maxRotationBoost);
    final effectiveThreshold = _stepThreshold + rotationBoost;

    // Diagnostic tracking
    _accelSampleCount++;
    if (rawMag > _maxRawInWindow) _maxRawInWindow = rawMag;
    if (_filteredMagnitude > _maxFilteredInWindow) {
      _maxFilteredInWindow = _filteredMagnitude;
    }

    // Detect peak: filtered was rising, now falling → check if raw peak
    // exceeded threshold during this rise.
    if (_rising && _filteredMagnitude < _prevFilteredMag && _rawPeakMag > effectiveThreshold) {
      final elapsed = timestampMs - _lastStepMs;
      if (elapsed > _stepCooldownMs) {
        debugPrint(
            '[HEATMAP:ACCEL] Peak accepted: '
            'rawPeak=${_rawPeakMag.toStringAsFixed(2)} '
            'filtered=${_prevFilteredMag.toStringAsFixed(2)} '
            'threshold=${effectiveThreshold.toStringAsFixed(2)} '
            'angVel=${_smoothedAngularVelocity.toStringAsFixed(2)} '
            'elapsed=${elapsed}ms');
        _peakCount++;
        _lastStepMs = timestampMs;
        _rawPeakMag = 0;
        _onStep(timestampMs);
      } else {
        debugPrint(
            '[HEATMAP:ACCEL] Peak rejected (cooldown): '
            'rawPeak=${_rawPeakMag.toStringAsFixed(2)} '
            'elapsed=${elapsed}ms < ${_stepCooldownMs}ms');
      }
    }

    // Near-miss: filtered was rising, now falling, raw peak was close but
    // didn't reach threshold
    if (_rising && _filteredMagnitude < _prevFilteredMag &&
        _rawPeakMag > 1.5 && _rawPeakMag <= effectiveThreshold) {
      debugPrint(
          '[HEATMAP:ACCEL] Near-miss peak: '
          'rawPeak=${_rawPeakMag.toStringAsFixed(2)} '
          'threshold=${effectiveThreshold.toStringAsFixed(2)} '
          '(missed by ${(effectiveThreshold - _rawPeakMag).toStringAsFixed(2)})');
    }

    // Track rising/falling on filtered signal
    _rising = _filteredMagnitude > _prevFilteredMag;
    _prevFilteredMag = _filteredMagnitude;

    // Track the maximum raw magnitude during the current rising phase
    if (_rising && rawMag > _rawPeakMag) {
      _rawPeakMag = rawMag;
    }

    // 2-second summary
    if (_lastSummaryMs == 0) _lastSummaryMs = timestampMs;
    if (timestampMs - _lastSummaryMs >= 2000) {
      debugPrint(
          '[HEATMAP:ACCEL] 2s summary: '
          'samples=$_accelSampleCount peaks=$_peakCount '
          'maxRaw=${_maxRawInWindow.toStringAsFixed(2)} '
          'maxFiltered=${_maxFilteredInWindow.toStringAsFixed(2)} '
          'threshold=${effectiveThreshold.toStringAsFixed(2)} '
          'angVel=${_smoothedAngularVelocity.toStringAsFixed(2)} '
          'totalSteps=$_stepCount');
      _accelSampleCount = 0;
      _peakCount = 0;
      _maxRawInWindow = 0;
      _maxFilteredInWindow = 0;
      _lastSummaryMs = timestampMs;
    }
  }

  void _onStep(int timestampMs) {
    // Validate step against speed/distance boundaries
    final validatedLength = _validator.validateStep(stepLength, timestampMs);
    if (validatedLength == null) {
      return;
    }

    _stepCount++;

    // Move position in the compass heading direction.
    // Heading: 0° = north (+y), 90° = east (+x).
    // In our coordinate system: x = east, y = north.
    _x += validatedLength * math.sin(_headingRad);
    _y += validatedLength * math.cos(_headingRad);

    // Track drift and check for revisit correction
    _driftEstimator.addStep(validatedLength);
    _driftEstimator.recordPosition(_stepCount, _x, _y);

    final correction = _driftEstimator.checkRevisit(_stepCount, _x, _y);
    if (correction != null) {
      _x += correction.dx;
      _y += correction.dy;
      debugPrint(
          '[HEATMAP:ACCEL] Revisit correction: '
          '(${correction.dx.toStringAsFixed(2)}, ${correction.dy.toStringAsFixed(2)}) '
          'confidence=${confidenceRadius.toStringAsFixed(1)}m');
    }

    _positionController.add(Offset(_x, _y));
    _stepController.add(_stepCount);

    debugPrint(
        '[HEATMAP:ACCEL] Step #$_stepCount '
        'heading=${headingDeg.toStringAsFixed(0)}deg '
        'pos=(${_x.toStringAsFixed(2)}, ${_y.toStringAsFixed(2)}) '
        'stepLen=${validatedLength.toStringAsFixed(2)}m '
        'confidence=\u00b1${confidenceRadius.toStringAsFixed(1)}m');
  }

  void stop() {
    _compassSub?.cancel();
    _compassSub = null;
    _accelSub?.cancel();
    _accelSub = null;
    _gyroSub?.cancel();
    _gyroSub = null;
  }

  void dispose() {
    stop();
    _positionController.close();
    _stepController.close();
  }
}
