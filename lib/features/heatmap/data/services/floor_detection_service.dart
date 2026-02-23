import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Detects floor changes via the barometric pressure sensor.
///
/// Records a baseline pressure on start. A sustained change of ≥ 0.3 hPa
/// (roughly one floor / ~3 meters) triggers a floor change event.
class FloorDetectionService {
  static const _floorThresholdHpa = 0.3;
  static const _sustainedMs = 2000; // pressure must hold for 2s

  double? _baselinePressure;
  int _currentFloor = 0;
  int _pendingFloor = 0;
  int _pendingStartMs = 0;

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

    _barometerSub = barometerEventStream(
      samplingPeriod: const Duration(milliseconds: 500),
    ).listen(_onPressure);

    _floorController.add(0);
  }

  void _onPressure(BarometerEvent event) {
    final pressure = event.pressure;

    if (_baselinePressure == null) {
      _baselinePressure = pressure;
      debugPrint(
          '[HEATMAP] Barometer baseline: ${pressure.toStringAsFixed(2)} hPa');
      return;
    }

    // Pressure decreases when going up, increases when going down.
    // Each floor ≈ 0.36 hPa.
    final delta = _baselinePressure! - pressure;
    final estimatedFloor = (delta / _floorThresholdHpa).round();

    final now = DateTime.now().millisecondsSinceEpoch;

    if (estimatedFloor != _pendingFloor) {
      _pendingFloor = estimatedFloor;
      _pendingStartMs = now;
    } else if (estimatedFloor != _currentFloor &&
        now - _pendingStartMs > _sustainedMs) {
      _currentFloor = estimatedFloor;
      _floorController.add(_currentFloor);
      debugPrint(
          '[HEATMAP] Floor changed to $_currentFloor  '
          '(pressure=${pressure.toStringAsFixed(2)} hPa, '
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
