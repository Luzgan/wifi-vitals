import 'dart:math' as math;

/// Combines the gyroscope and the compass into one walking direction.
///
/// The gyroscope follows turns quickly but slowly wanders off. The compass
/// knows where north is but jumps around indoors. So turns come from the
/// gyroscope, and every compass reading pulls the result a little towards
/// itself:
///
///   on a gyroscope reading:  heading += turning speed * time
///   on a compass reading:    heading += (1 - alpha) * (compass - heading)
///
/// The compass plugin delivers at most about 31 readings per second, so with
/// alpha 0.97 the heading closes two thirds of a gap to the compass in about
/// one second.
///
/// Without a compass the heading starts at 0, so "up" on the map is the
/// direction the phone pointed in at the start instead of north.
class HeadingFilter {
  /// Share of the old heading that is kept on every compass reading.
  final double alpha;

  /// Gyroscope readings further apart than this are not used.
  static const _maxGyroGapSec = 0.5;

  double _headingRad = 0;

  /// Added to every compass reading. Not zero only when the compass came in
  /// after the walk had already begun without it.
  double _compassOffsetRad = 0;
  int _lastGyroTimestampUs = 0;
  bool _hasCompassReference = false;
  bool _alignToNextCompass = false;
  bool _hasWalked = false;

  HeadingFilter({this.alpha = 0.97});

  /// Current heading in radians, from 0 to 2 pi, clockwise.
  double get headingRad => _headingRad;

  /// Current heading in degrees, from 0 to 360, clockwise.
  double get headingDeg => _headingRad * 180 / math.pi;

  /// Whether a compass reading has been used yet.
  bool get hasCompassReference => _hasCompassReference;

  /// Tell the filter that a step was taken with the current heading.
  ///
  /// From then on the map has a fixed orientation. A compass that only starts
  /// now must not turn the rest of the walk against the part already drawn.
  void markStep() => _hasWalked = true;

  /// Use the next compass reading as it is. Call after a break in which turns
  /// may have been missed.
  void alignToNextCompass() => _alignToNextCompass = true;

  void updateCompass(double compassRad) {
    if (!_hasCompassReference) {
      _hasCompassReference = true;
      _alignToNextCompass = false;
      if (_hasWalked) {
        _compassOffsetRad = _shortestTurn(_headingRad, compassRad);
      } else {
        _headingRad = _normalize(compassRad);
      }
      return;
    }

    final target = compassRad + _compassOffsetRad;
    if (_alignToNextCompass) {
      _alignToNextCompass = false;
      _headingRad = _normalize(target);
      return;
    }
    final gap = _shortestTurn(target, _headingRad);
    _headingRad = _normalize(_headingRad + (1 - alpha) * gap);
  }

  /// [yawRadPerSec] is the turning speed seen from above, clockwise positive.
  void updateGyro(double yawRadPerSec, int timestampUs) {
    if (_lastGyroTimestampUs > 0) {
      final dtSec = (timestampUs - _lastGyroTimestampUs) / 1e6;
      if (dtSec > 0 && dtSec < _maxGyroGapSec) {
        _headingRad = _normalize(_headingRad + yawRadPerSec * dtSec);
      }
    }
    _lastGyroTimestampUs = timestampUs;
  }

  void reset() {
    _headingRad = 0;
    _compassOffsetRad = 0;
    _lastGyroTimestampUs = 0;
    _hasCompassReference = false;
    _alignToNextCompass = false;
    _hasWalked = false;
  }

  /// Signed shortest turn from [from] to [to], between -pi and pi.
  static double _shortestTurn(double to, double from) {
    final turn = (to - from) % (2 * math.pi);
    return turn > math.pi ? turn - 2 * math.pi : turn;
  }

  static double _normalize(double rad) => rad % (2 * math.pi);
}
