import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/services/wifi_info_service.dart';
import '../../../data/services/ping_service.dart';
import '../../../data/models/wifi_info.dart';
import '../../../data/models/ping_result.dart';
import 'metric_history.dart';

// Service singletons
final wifiInfoServiceProvider = Provider((ref) => WifiInfoService());
final pingServiceProvider = Provider((ref) => PingService());

// Combined WiFi + Ping tick (every 3 seconds, both measured concurrently)
final _liveTickProvider =
    StreamProvider<(WifiInfo?, PingResult)>((ref) async* {
  final wifiService = ref.watch(wifiInfoServiceProvider);
  final pingService = ref.watch(pingServiceProvider);
  const fallbackPing = PingResult(averageLatency: null, packetLoss: 100, jitter: null);
  while (true) {
    final results = await Future.wait([
      wifiService.getCurrentWifiInfo().catchError((_) => null),
      pingService.measureLatency(count: 3).catchError((_) => fallbackPing),
    ]);
    yield (results[0] as WifiInfo?, results[1] as PingResult);
    await Future.delayed(const Duration(seconds: 3));
  }
});

// Derived individual providers (kept for backward compatibility)
final liveWifiInfoProvider = Provider<AsyncValue<WifiInfo?>>((ref) {
  final tick = ref.watch(_liveTickProvider);
  return tick.whenData((data) => data.$1);
});

final livePingProvider = Provider<AsyncValue<PingResult>>((ref) {
  final tick = ref.watch(_liveTickProvider);
  return tick.whenData((data) => data.$2);
});

// Tracks consecutive null-wifi ticks. Used by dashboard to show loading
// until first data arrives, and only show disconnected after 2 null ticks.
// Listens to _liveTickProvider (not liveWifiInfoProvider) because ref.listen
// skips notifications when the value is unchanged (AsyncData(null) == AsyncData(null)),
// which would prevent the counter from incrementing on repeated null ticks.
final nullWifiTickCountProvider = StateNotifierProvider<_NullWifiTickNotifier, int>((ref) {
  final notifier = _NullWifiTickNotifier();
  ref.listen(_liveTickProvider, (_, next) {
    next.whenData((data) {
      if (data.$1 == null) {
        notifier.increment();
      } else {
        notifier.reset();
      }
    });
  });
  return notifier;
});

class _NullWifiTickNotifier extends StateNotifier<int> {
  _NullWifiTickNotifier() : super(0);
  void increment() => state = state + 1;
  void reset() => state = 0;
}

// Metric history (last 10 readings)
final signalHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(liveWifiInfoProvider, (_, next) {
    next.whenData((wifi) => notifier.push(wifi?.rssi.toDouble()));
  });
  return notifier;
});

final latencyHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(livePingProvider, (_, next) {
    next.whenData((ping) => notifier.push(ping.averageLatency));
  });
  return notifier;
});

final jitterHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(livePingProvider, (_, next) {
    next.whenData((ping) => notifier.push(ping.jitter));
  });
  return notifier;
});

final rxSpeedHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(liveWifiInfoProvider, (_, next) {
    next.whenData((wifi) => notifier.push(wifi?.rxLinkSpeed));
  });
  return notifier;
});

final txSpeedHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(liveWifiInfoProvider, (_, next) {
    next.whenData((wifi) => notifier.push(wifi?.txLinkSpeed));
  });
  return notifier;
});

final packetLossHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen(livePingProvider, (_, next) {
    next.whenData((ping) => notifier.push(ping.packetLoss));
  });
  return notifier;
});

// Connection stability score (0-100). Computed from signal + latency variance.
// 100 = rock-solid, 0 = wildly fluctuating.
final stabilityScoreProvider = Provider<double?>((ref) {
  final signalHist = ref.watch(signalHistoryProvider);
  final latencyHist = ref.watch(latencyHistoryProvider);
  return computeStabilityScore(signalHist, latencyHist);
});

/// Pure function: computes stability from signal + latency history.
/// Returns null until we have enough data (≥3 non-null readings total).
///
/// Uses absolute standard deviation (not coefficient of variation) so that
/// e.g. latency bouncing 10→40ms scores as "moderate" rather than "terrible".
///
/// Thresholds:
///   Signal:  stddev 0 → 100,  ≥10 dBm → 0
///   Latency: stddev 0 → 100,  ≥30 ms  → 0
double? computeStabilityScore(
  List<double?> signalHistory,
  List<double?> latencyHistory,
) {
  final signals = signalHistory.whereType<double>().toList();
  final latencies = latencyHistory.whereType<double>().toList();

  // Need at least 3 readings from at least one metric
  if (signals.length < 3 && latencies.length < 3) return null;

  final hasSig = signals.length >= 2;
  final hasLat = latencies.length >= 2;
  if (!hasSig && !hasLat) return null;

  double stddev(List<double> values) {
    final mean = values.reduce((a, b) => a + b) / values.length;
    final variance =
        values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
            values.length;
    return math.sqrt(variance);
  }

  // Map stddev to 0-100 sub-score: 0 → 100, ≥maxSd → 0
  double subScore(double sd, double maxSd) =>
      ((1.0 - sd / maxSd) * 100).clamp(0.0, 100.0);

  // Only blend metrics we actually have data for
  double score;
  if (hasSig && hasLat) {
    final sigScore = subScore(stddev(signals), 10); // 10 dBm
    final latScore = subScore(stddev(latencies), 30); // 30 ms
    score = sigScore * 0.4 + latScore * 0.6;
  } else if (hasLat) {
    score = subScore(stddev(latencies), 30);
  } else {
    score = subScore(stddev(signals), 10);
  }

  return score;
}

final stabilityHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  // Push on every tick (including null for early ticks) to stay in sync
  // with other history providers. Read score after signal/latency update.
  ref.listen(signalHistoryProvider, (_, _) {
    notifier.push(ref.read(stabilityScoreProvider));
  });
  return notifier;
});

// Channel congestion — synced to the combined tick but rate-limited to ~30s
// because Android throttles WiFi scans (4 per 2 min).
final channelCongestionProvider = StateNotifierProvider<_CongestionNotifier, AsyncValue<int?>>((ref) {
  final wifiService = ref.watch(wifiInfoServiceProvider);
  final notifier = _CongestionNotifier(wifiService);
  ref.listen(_liveTickProvider, (_, _) => notifier.maybeScan());
  return notifier;
});

class _CongestionNotifier extends StateNotifier<AsyncValue<int?>> {
  final WifiInfoService _wifiService;
  DateTime? _lastScan;
  static const _scanInterval = Duration(seconds: 30);

  _CongestionNotifier(this._wifiService) : super(const AsyncValue.loading());

  Future<void> maybeScan() async {
    final now = DateTime.now();
    if (_lastScan != null && now.difference(_lastScan!) < _scanInterval) return;
    _lastScan = now;
    try {
      final result = await _wifiService.getChannelCongestion();
      if (mounted) state = AsyncValue.data(result);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }
}

final congestionHistoryProvider =
    StateNotifierProvider<MetricHistoryNotifier, List<double?>>((ref) {
  final notifier = MetricHistoryNotifier();
  ref.listen<AsyncValue<int?>>(channelCongestionProvider, (_, next) {
    next.whenData((count) => notifier.push(count?.toDouble()));
  });
  return notifier;
});

