import 'dart:math' as math;

/// Works out how fast the phone turns as seen from above.
///
/// The gyroscope measures around the phone's own axes. Held flat, turning on
/// the spot shows up around the axis that points out of the screen. Held at
/// 45 degrees, only 70% of the turn does, and a 90 degree corner would be
/// drawn as 64 degrees. Gravity tells which way is up, so the turn can be
/// measured around the real vertical however the phone is held.
class YawRate {
  /// Share of each new reading in the smoothed gravity direction. At 15
  /// readings per second the shaking of a step averages out in under a second.
  static const _smoothing = 0.1;

  double _x = 0;
  double _y = 0;
  double _z = 1;
  bool _hasGravity = false;

  /// Feed an accelerometer reading that includes gravity.
  void updateGravity(double x, double y, double z) {
    if (!_hasGravity) {
      _x = x;
      _y = y;
      _z = z;
      _hasGravity = true;
      return;
    }
    _x += _smoothing * (x - _x);
    _y += _smoothing * (y - _y);
    _z += _smoothing * (z - _z);
  }

  /// Turning speed in radians per second, clockwise positive.
  double clockwise(double gyroX, double gyroY, double gyroZ) {
    final length = math.sqrt(_x * _x + _y * _y + _z * _z);
    if (length < 1e-6) return -gyroZ;
    // Sensors count a counterclockwise turn as positive, headings clockwise.
    return -(gyroX * _x + gyroY * _y + gyroZ * _z) / length;
  }

  void reset() {
    _x = 0;
    _y = 0;
    _z = 1;
    _hasGravity = false;
  }
}
