import 'dart:math' as math;
import '../../../data/models/ping_result.dart';

/// The last rounds of every metric, one value per round.
///
/// A round adds one value to each list, null when there was nothing to
/// measure. So the same place in two lists always means the same moment.
class MetricHistory {
  static const _length = 10;

  final List<double?> signal;
  final List<double?> latency;
  final List<double?> jitter;
  final List<double?> rxSpeed;
  final List<double?> txSpeed;
  final List<double?> packetLoss;
  final List<double?> stability;

  const MetricHistory({
    this.signal = const [],
    this.latency = const [],
    this.jitter = const [],
    this.rxSpeed = const [],
    this.txSpeed = const [],
    this.packetLoss = const [],
    this.stability = const [],
  });

  MetricHistory add({
    double? signal,
    double? latency,
    double? jitter,
    double? rxSpeed,
    double? txSpeed,
    double? packetLoss,
  }) {
    final signals = _push(this.signal, signal);
    final latencies = _push(this.latency, latency);
    return MetricHistory(
      signal: signals,
      latency: latencies,
      jitter: _push(this.jitter, jitter),
      rxSpeed: _push(this.rxSpeed, rxSpeed),
      txSpeed: _push(this.txSpeed, txSpeed),
      packetLoss: _push(this.packetLoss, packetLoss),
      stability: _push(stability, computeStabilityScore(signals, latencies)),
    );
  }

  static List<double?> _push(List<double?> list, double? value) =>
      [...list.skip(math.max(0, list.length - _length + 1)), value];
}

/// Packet loss over the last pings.
///
/// One round has 3 pings, so a single round could only show 0, 33, 67 or
/// 100%. Over 100 pings one lost ping is 1%.
class PacketLossWindow {
  static const _pings = 100;

  /// With fewer pings than this, one lost ping would look like a bad network.
  static const _enough = 25;

  final List<PingResult> _rounds = [];

  void add(PingResult round) {
    if (round.sent == 0) return;
    _rounds.add(round);
    while (_sent - _rounds.first.sent >= _pings) {
      _rounds.removeAt(0);
    }
  }

  /// Forget everything, for example on another network.
  void clear() => _rounds.clear();

  int get _sent => _rounds.fold(0, (sum, r) => sum + r.sent);
  int get _lost => _rounds.fold(0, (sum, r) => sum + r.lost);

  /// Lost pings in percent. Null until there are enough pings to tell, except
  /// when not a single one was answered.
  double? get percent {
    final sent = _sent;
    if (sent == 0) return null;
    if (_lost == sent) return 100;
    return sent < _enough ? null : _lost / sent * 100;
  }
}

/// Stability from 0 to 100, from how much signal and latency vary.
///
/// Null until one of them has 3 readings. Uses the standard deviation itself
/// and not its share of the average, so that latency moving between 10 and
/// 40 ms counts as moderate:
///
///   Signal:  0 dBm gives 100 points, 10 dBm or more gives 0
///   Latency: 0 ms gives 100 points, 30 ms or more gives 0
///
/// With both known, the signal counts 40% and the latency 60%.
double? computeStabilityScore(
  List<double?> signalHistory,
  List<double?> latencyHistory,
) {
  final signals = signalHistory.whereType<double>().toList();
  final latencies = latencyHistory.whereType<double>().toList();

  if (signals.length < 3 && latencies.length < 3) return null;

  double points(List<double> values, double worst) =>
      ((1 - _standardDeviation(values) / worst) * 100).clamp(0.0, 100.0);

  final hasSignal = signals.length >= 2;
  final hasLatency = latencies.length >= 2;
  if (hasSignal && hasLatency) {
    return points(signals, 10) * 0.4 + points(latencies, 30) * 0.6;
  }
  return hasLatency ? points(latencies, 30) : points(signals, 10);
}

double _standardDeviation(List<double> values) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final squares = values.map((v) => (v - mean) * (v - mean));
  return math.sqrt(squares.reduce((a, b) => a + b) / values.length);
}
