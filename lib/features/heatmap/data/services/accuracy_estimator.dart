/// How far the shown position may be from the real one, in meters.
///
///   0.5 + 15% of the distance from the start + 2% of the distance walked
///
/// A wrong step length or a tilted compass grows with the distance from the
/// start and mostly cancels out on the way back. Single missed steps and
/// magnetic spots add up with every meter walked.
///
/// The numbers come from a simulation with typical errors (step length 8%,
/// direction 5 degrees, magnetic spots 10 degrees, 2% of steps missed). The
/// real error stayed inside this radius about 8 times out of 10. They are not
/// measured on phones.
class AccuracyEstimator {
  static const baseMeters = 0.5;
  static const perMeterFromStart = 0.15;
  static const perMeterWalked = 0.02;

  const AccuracyEstimator._();

  static double radius({required double walked, required double fromStart}) =>
      baseMeters + perMeterFromStart * fromStart + perMeterWalked * walked;
}
