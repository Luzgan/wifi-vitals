import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Detects floor changes via the barometric pressure sensor.
///
/// Records a baseline pressure on start. A sustained change of ≥ 0.3 hPa
/// (roughly one floor / ~3 meters) triggers a floor change event.
/// Raw pressure readings are smoothed with an EMA filter to reduce noise
/// that would otherwise prevent the debounce timer from completing.
class FloorDetectionService {
  static const _floorThresholdHpa = 0.3;
  static const _sustainedMs = 2000; // pressure must hold for 2s

  /// EMA alpha for pressure smoothing. At 2 Hz sampling, gives a time
  /// constant of ~1.2 seconds — fast enough to respond to real floor changes
  /// while filtering out ±0.05–0.1 hPa barometric noise.
  static const _pressureEmaAlpha = 0.3;

  double? _baselinePressure;
  int _currentFloor = 0;
  int _pendingFloor = 0;
  int _pendingStartMs = 0;

  // EMA state
  double _smoothedPressure = 0;
  bool _smoothedInitialized = false;

  StreamSubscription<BarometerEvent>? _barometerSub;
  final _floorController = StreamController<int>.broadcast();

  /// Stream of current floor number (0-based, relative to start).
  Stream<int> get floorStream => _floorController.stream;

  /// Current floor.
  int get currentFloor => _currentFloor;

  void start() {
    _baselinePressure = null;
    _currentFloor = 0;
    _pendingFloor = 0;
    _pendingStartMs = 0;
    _smoothedPressure = 0;
    _smoothedInitialized = false;

    _barometerSub = barometerEventStream(
      samplingPeriod: const Duration(milliseconds: 500),
    ).listen((event) => processPressureSample(event.pressure));

    _floorController.add(0);
  }

  /// Process a single pressure reading. Applies EMA smoothing, then runs
  /// floor estimation with debounce.
  ///
  /// Exposed for unit testing — call with synthetic pressure sequences
  /// instead of requiring a real barometer stream.
  @visibleForTesting
  void processPressureSample(double pressure, {int? timestampMs}) {
    // EMA smoothing: reduces ±0.05–0.1 hPa barometric noise
    if (!_smoothedInitialized) {
      _smoothedPressure = pressure;
      _smoothedInitialized = true;
    } else {
      _smoothedPressure =
          _pressureEmaAlpha * pressure + (1 - _pressureEmaAlpha) * _smoothedPressure;
    }

    if (_baselinePressure == null) {
      _baselinePressure = _smoothedPressure;
      debugPrint(
          '[HEATMAP] Barometer baseline: ${_smoothedPressure.toStringAsFixed(2)} hPa');
      return;
    }

    // Pressure decreases when going up, increases when going down.
    // Each floor ≈ 0.36 hPa.
    final delta = _baselinePressure! - _smoothedPressure;
    final estimatedFloor = (delta / _floorThresholdHpa).round();

    final now = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

    if (estimatedFloor != _pendingFloor) {
      _pendingFloor = estimatedFloor;
      _pendingStartMs = now;
    } else if (estimatedFloor != _currentFloor &&
        now - _pendingStartMs > _sustainedMs) {
      _currentFloor = estimatedFloor;
      _floorController.add(_currentFloor);
      debugPrint(
          '[HEATMAP] Floor changed to $_currentFloor  '
          '(smoothed=${_smoothedPressure.toStringAsFixed(2)} hPa, '
          'Δ=${delta.toStringAsFixed(3)} hPa)');
    }
  }

  void stop() {
    _barometerSub?.cancel();
    _barometerSub = null;
  }

  void dispose() {
    stop();
    _floorController.close();
  }
}
